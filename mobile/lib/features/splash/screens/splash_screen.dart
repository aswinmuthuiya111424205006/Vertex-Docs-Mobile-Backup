import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/security/biometric_service.dart';
import '../../../core/services/external_pdf_intent_service.dart';
import '../../../shared/widgets/vertex_logo.dart';
import '../../auth/providers/auth_provider.dart';
import '../../documents/providers/document_provider.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _animController;
  late Animation<double> _scaleAnimation;
  late Animation<double> _fadeAnimation;
  bool _hasNavigated = false;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 350),
    );

    _scaleAnimation = Tween<double>(begin: 0.90, end: 1.0).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeOutCubic),
    );

    _fadeAnimation = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _animController, curve: Curves.easeIn));

    _animController.forward();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkAuthAndNavigate();
    });
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  Future<void> _checkAuthAndNavigate() async {
    if (_hasNavigated) return;
    final isAuthenticated = await context.read<AuthProvider>().initializeAuth();

    if (!mounted || _hasNavigated) return;

    if (isAuthenticated) {
      final biometricEnabled = await BiometricService.isBiometricLockEnabled();
      if (biometricEnabled) {
        final authed = await BiometricService.authenticate(
          reason: 'Authenticate with biometrics to unlock Vertex Docs Vault',
        );
        if (!authed && mounted && !_hasNavigated) {
          _hasNavigated = true;
          Navigator.of(context).pushReplacementNamed('/login');
          return;
        }
      }

      if (!mounted || _hasNavigated) return;
      final user = context.read<AuthProvider>().currentUser;
      if (user != null) {
        final docProvider = context.read<DocumentProvider>();
        docProvider.updateSubscriptionStatus(
          user.hasCloudAccess,
          user.storagePlan,
        );
        unawaited(docProvider.setUserId(user.id));
      }
      final targetRoute = (user != null && user.isAdmin)
          ? '/admin'
          : '/dashboard';
      _hasNavigated = true;
      Navigator.of(context).pushReplacementNamed(targetRoute);
      ExternalPdfIntentService.instance.markNavigationReady();
    } else {
      _hasNavigated = true;
      Navigator.of(context).pushReplacementNamed('/login');
      ExternalPdfIntentService.instance.markNavigationReady();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        children: [
          // Ambient Gradient Accents
          Positioned(
            top: -120,
            right: -100,
            child: Container(
              width: 320,
              height: 320,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    AppColors.primary.withValues(alpha: 0.12),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            bottom: -150,
            left: -80,
            child: Container(
              width: 360,
              height: 360,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    AppColors.emeraldGreen.withValues(alpha: 0.12),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),

          // Central Branding Content
          SafeArea(
            child: SizedBox.expand(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const SizedBox(height: 40),

                  // Center Logo with Animated Scale & Fade
                  Center(
                    child: FadeTransition(
                      opacity: _fadeAnimation,
                      child: ScaleTransition(
                        scale: _scaleAnimation,
                        child: const VertexLogo(
                          size: 96,
                          showText: true,
                          isDark: false,
                        ),
                      ),
                    ),
                  ),

                  // Bottom Loader & Versioning
                  FadeTransition(
                    opacity: _fadeAnimation,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 36.0),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 140,
                            height: 3.5,
                            decoration: BoxDecoration(
                              color: AppColors.border,
                              borderRadius: BorderRadius.circular(2),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(2),
                              child: const LinearProgressIndicator(
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  AppColors.primary,
                                ),
                                backgroundColor: Colors.transparent,
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: const BoxDecoration(
                                  color: AppColors.primary,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 8),
                              const Text(
                                'Enterprise PDF Platform v1.0',
                                style: TextStyle(
                                  color: AppColors.textSecondary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 0.3,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
