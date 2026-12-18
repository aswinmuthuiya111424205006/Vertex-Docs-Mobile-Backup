import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/services/external_pdf_intent_service.dart';
import '../../../shared/widgets/custom_text_field.dart';
import '../../../shared/widgets/google_logo.dart';
import '../../../shared/widgets/primary_button.dart';
import '../../../shared/widgets/vertex_logo.dart';
import '../../documents/providers/document_provider.dart';
import '../../pdf_tools/screens/full_screen_pdf_viewer_screen.dart';
import '../providers/auth_provider.dart';
import 'authenticator_login_screen.dart';
import 'forgot_password_screen.dart';
import 'register_screen.dart';

class LoginScreen extends StatefulWidget {
  final String? initialEmail;

  const LoginScreen({super.key, this.initialEmail});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _emailController;
  final _passwordController = TextEditingController();
  bool _isPasswordVisible = false;
  bool _isGoogleSigningIn = false;
  bool _showWakeupMessage = false;
  String? _recoverableError;
  Timer? _wakeupTimer;

  void _startWakeupTimer() {
    _wakeupTimer?.cancel();
    if (mounted && _showWakeupMessage) {
      setState(() => _showWakeupMessage = false);
    }
    _wakeupTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) {
        setState(() => _showWakeupMessage = true);
      }
    });
  }

  void _stopWakeupTimer() {
    _wakeupTimer?.cancel();
    _wakeupTimer = null;
    if (mounted && _showWakeupMessage) {
      setState(() => _showWakeupMessage = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _emailController = TextEditingController(text: widget.initialEmail ?? '');
  }

  @override
  void dispose() {
    _stopWakeupTimer();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submitLogin() async {
    final authProvider = context.read<AuthProvider>();
    if (authProvider.isLoading || _isGoogleSigningIn) return;
    if (!_formKey.currentState!.validate()) return;

    FocusScope.of(context).unfocus();
    if (_recoverableError != null) {
      setState(() => _recoverableError = null);
    }

    final normalizedEmail = _emailController.text.trim().toLowerCase();
    _startWakeupTimer();
    final bool success;
    try {
      success = await authProvider.login(
        email: normalizedEmail,
        password: _passwordController.text,
      );
    } finally {
      _stopWakeupTimer();
    }

    if (success && mounted) {
      final user = authProvider.currentUser;
      if (user != null) {
        final docProvider = context.read<DocumentProvider>();
        docProvider.updateSubscriptionStatus(
          user.hasCloudAccess,
          user.storagePlan,
        );
        docProvider.setUserId(user.id);
      }
      final targetRoute = (user != null && user.isAdmin)
          ? '/admin'
          : '/dashboard';
      Navigator.of(context).pushReplacementNamed(targetRoute);
      final pendingExternal = ExternalPdfIntentService.instance
          .consumePendingSaveAfterLogin();
      if (pendingExternal != null) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => FullScreenPdfViewerScreen(
              initialFile: pendingExternal.file,
              title: pendingExternal.fileName,
            ),
          ),
        );
      }
    } else if (mounted && authProvider.pendingMfaChallengeToken != null) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => AuthenticatorLoginScreen(
            email: authProvider.pendingMfaEmail ?? normalizedEmail,
          ),
        ),
      );
    } else if (mounted && authProvider.errorMessage != null) {
      final msg = authProvider.errorMessage!;
      final lower = msg.toLowerCase();
      final isRecoverableNetwork =
          lower.contains('timed out') ||
          lower.contains('waking up') ||
          lower.contains('network') ||
          lower.contains('503') ||
          lower.contains('connection');
      if (isRecoverableNetwork) {
        setState(() => _recoverableError = msg);
        return;
      }
      final isUnknownUser =
          lower.contains('register') || lower.contains('no account');
      final isWrongPassword = lower.contains('incorrect password');

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: AppColors.error,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 5),
          action: isUnknownUser
              ? SnackBarAction(
                  label: 'Register',
                  textColor: Colors.white,
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (ctx) => const RegisterScreen(),
                      ),
                    );
                  },
                )
              : isWrongPassword
              ? SnackBarAction(
                  label: 'Reset',
                  textColor: Colors.white,
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (ctx) =>
                            ForgotPasswordScreen(initialEmail: normalizedEmail),
                      ),
                    );
                  },
                )
              : null,
        ),
      );
    }
  }

  Future<void> _submitGoogleLogin() async {
    if (_isGoogleSigningIn) return;

    FocusScope.of(context).unfocus();
    setState(() => _isGoogleSigningIn = true);
    _startWakeupTimer();

    final authProvider = context.read<AuthProvider>();
    final bool success;
    try {
      success = await authProvider.signInWithGoogle();
    } finally {
      _stopWakeupTimer();
    }

    if (!mounted) return;
    setState(() => _isGoogleSigningIn = false);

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
      final targetRoute = (user != null && user.isAdmin)
          ? '/admin'
          : '/dashboard';
      Navigator.of(context).pushReplacementNamed(targetRoute);
      final pendingExternal = ExternalPdfIntentService.instance
          .consumePendingSaveAfterLogin();
      if (pendingExternal != null) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => FullScreenPdfViewerScreen(
              initialFile: pendingExternal.file,
              title: pendingExternal.fileName,
            ),
          ),
        );
      }
    } else if (authProvider.errorMessage != null) {
      final msg = authProvider.errorMessage!;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: AppColors.error,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 5),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final authProvider = context.watch<AuthProvider>();
    final screenHeight = MediaQuery.of(context).size.height;
    final isCompact = screenHeight < 720;

    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        toolbarHeight: isCompact ? 38 : 46,
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(
              horizontal: isCompact ? 20.0 : 24.0,
              vertical: isCompact ? 4.0 : 12.0,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Form(
                key: _formKey,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Brand Icon & Badge
                    Center(
                      child: VertexLogo(
                        size: isCompact ? 46 : 60,
                        showText: false,
                      ),
                    ),
                    SizedBox(height: isCompact ? 10 : 16),

                    // Header Titles
                    Text(
                      'Welcome to Vertex Docs',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: isCompact ? 20 : 23,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textColor(context),
                        letterSpacing: -0.5,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Secure on-device & cloud document intelligence',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: isCompact ? 12.5 : 13.5,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textSecondaryColor(context),
                      ),
                    ),
                    SizedBox(height: isCompact ? 14 : 22),

                    // Card Container
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: isCompact ? 18.0 : 24.0,
                        vertical: isCompact ? 16.0 : 22.0,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceCardColor(context),
                        borderRadius: BorderRadius.circular(
                          isCompact ? 20 : 24,
                        ),
                        border: Border.all(
                          color: AppColors.borderColor(context),
                        ),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x0A101638),
                            blurRadius: 20,
                            offset: Offset(0, 8),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Email Field
                          CustomTextField(
                            label: 'Email Address',
                            hint: 'name@example.com',
                            controller: _emailController,
                            keyboardType: TextInputType.emailAddress,
                            prefixIcon: Icons.email_outlined,
                            validator: (value) {
                              if (value == null || value.trim().isEmpty) {
                                return 'Email is required';
                              }
                              final regex = RegExp(
                                r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$',
                              );
                              if (!regex.hasMatch(value.trim())) {
                                return 'Please enter a valid email address';
                              }
                              return null;
                            },
                          ),
                          SizedBox(height: isCompact ? 12 : 16),

                          // Password Field
                          CustomTextField(
                            label: 'Password',
                            hint: 'Enter your password',
                            controller: _passwordController,
                            isPassword: true,
                            isPasswordVisible: _isPasswordVisible,
                            prefixIcon: Icons.lock_outline_rounded,
                            onTogglePasswordVisibility: () {
                              setState(() {
                                _isPasswordVisible = !_isPasswordVisible;
                              });
                            },
                            validator: (value) {
                              if (value == null || value.isEmpty) {
                                return 'Password is required';
                              }
                              if (value.length < 6) {
                                return 'Password must be at least 6 characters';
                              }
                              return null;
                            },
                          ),
                          SizedBox(height: isCompact ? 8 : 10),

                          // Forgot Password Action
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (context) => ForgotPasswordScreen(
                                      initialEmail: _emailController.text
                                          .trim(),
                                    ),
                                  ),
                                );
                              },
                              style: TextButton.styleFrom(
                                padding: EdgeInsets.zero,
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              child: Text(
                                'Forgot Password?',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.primaryColor(context),
                                ),
                              ),
                            ),
                          ),
                          SizedBox(height: isCompact ? 14 : 20),

                          // Login Button
                          PrimaryButton(
                            label: 'Sign In',
                            height: isCompact ? 48 : 52,
                            isLoading:
                                authProvider.isLoading && !_isGoogleSigningIn,
                            onPressed:
                                (authProvider.isLoading || _isGoogleSigningIn)
                                ? null
                                : _submitLogin,
                          ),
                          if (_recoverableError != null &&
                              !authProvider.isLoading) ...[
                            const SizedBox(height: 12),
                            Container(
                              key: const Key('login_retry_banner'),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.error.withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: AppColors.error.withValues(alpha: 0.3),
                                ),
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.cloud_off_rounded,
                                    size: 18,
                                    color: AppColors.error,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      _recoverableError!,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: AppColors.error,
                                      ),
                                    ),
                                  ),
                                  TextButton(
                                    key: const Key('login_retry_button'),
                                    onPressed:
                                        (authProvider.isLoading ||
                                            _isGoogleSigningIn)
                                        ? null
                                        : _submitLogin,
                                    child: const Text('Retry'),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          if (authProvider.isLoading && _showWakeupMessage) ...[
                            const SizedBox(height: 10),
                            Row(
                              key: const Key('login_wakeup_notice'),
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: AppColors.primaryColor(context),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    'Backend server is waking up — please wait up to 30 seconds...',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                      color: AppColors.textSecondaryColor(
                                        context,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                          SizedBox(height: isCompact ? 12 : 16),

                          // OR Divider
                          Row(
                            children: [
                              Expanded(
                                child: Divider(
                                  color: AppColors.borderColor(context),
                                  thickness: 1,
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                ),
                                child: Text(
                                  'OR',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textSecondaryColor(context)
                                        .withValues(alpha: 0.8),
                                    letterSpacing: 0.8,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Divider(
                                  color: AppColors.borderColor(context),
                                  thickness: 1,
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: isCompact ? 12 : 16),

                          // Continue with Google Button - Guaranteed visible unconditionally
                          Material(
                            color: Colors.transparent,
                            child: InkWell(
                              onTap:
                                  (authProvider.isLoading || _isGoogleSigningIn)
                                  ? null
                                  : _submitGoogleLogin,
                              borderRadius: BorderRadius.circular(16),
                              child: Container(
                                height: isCompact ? 48 : 52,
                                decoration: BoxDecoration(
                                  color: AppColors.isDarkMode(context)
                                      ? AppColors.darkSecondaryCard
                                      : Colors.white,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: AppColors.isDarkMode(context)
                                        ? AppColors.darkBorder
                                        : const Color(0xFFD3D8E0),
                                    width: 1.2,
                                  ),
                                  boxShadow: const [
                                    BoxShadow(
                                      color: Color(0x06000000),
                                      blurRadius: 8,
                                      offset: Offset(0, 2),
                                    ),
                                  ],
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      if (_isGoogleSigningIn) ...[
                                        SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2.2,
                                            valueColor:
                                                AlwaysStoppedAnimation<Color>(
                                                  AppColors.primaryColor(
                                                    context,
                                                  ),
                                                ),
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Flexible(
                                          child: Text(
                                            'Connecting to Google...',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w600,
                                              color: AppColors.textColor(
                                                context,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ] else ...[
                                        const GoogleLogo(size: 20),
                                        const SizedBox(width: 10),
                                        Flexible(
                                          child: Text(
                                            'Continue with Google',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w600,
                                              color:
                                                  AppColors.isDarkMode(context)
                                                  ? AppColors.darkTextPrimary
                                                  : const Color(0xFF1F1F1F),
                                              letterSpacing: 0.1,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: isCompact ? 14 : 22),

                    // Sign Up Prompt
                    Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          "Don't have an account? ",
                          style: TextStyle(
                            fontSize: 14,
                            color: AppColors.textSecondaryColor(context),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        GestureDetector(
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (context) => const RegisterScreen(),
                              ),
                            );
                          },
                          child: Text(
                            'Create Account',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: AppColors.primaryColor(context),
                            ),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: isCompact ? 8 : 16),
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
