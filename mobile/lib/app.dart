import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'core/localization/app_localizations.dart';
import 'core/localization/locale_provider.dart';
import 'core/services/external_pdf_intent_service.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_provider.dart';
import 'features/auth/providers/auth_provider.dart';
import 'features/auth/screens/forgot_password_screen.dart';
import 'features/auth/screens/login_screen.dart';
import 'features/auth/screens/register_screen.dart';
import 'features/dashboard/screens/dashboard_screen.dart';
import 'features/documents/providers/document_provider.dart';
import 'features/documents/providers/document_search_provider.dart';
import 'features/documents/screens/documents_screen.dart';
import 'features/editor/screens/word_editor_screen.dart';
import 'features/pdf_tools/providers/tool_search_provider.dart';
import 'features/pdf_tools/screens/pdf_tools_screen.dart';
import 'features/splash/screens/splash_screen.dart';
import 'features/subscription/providers/subscription_provider.dart';
import 'features/subscription/screens/compare_plans_screen.dart';
import 'features/subscription/screens/manage_subscription_screen.dart';
import 'features/subscription/screens/subscription_expired_screen.dart';
import 'features/subscription/screens/upgrade_to_pro_screen.dart';
import 'features/upload/screens/upload_document_screen.dart';
import 'features/ai_assistant/providers/ai_assistant_provider.dart';
import 'features/ai_assistant/screens/ai_chat_screen.dart';
import 'features/ai_assistant/screens/vertex_ai_dashboard_screen.dart';
import 'features/payments/providers/payment_provider.dart';
import 'features/payments/presentation/screens/payment_history_screen.dart';
import 'features/legal/screens/terms_of_service_screen.dart';
import 'features/legal/screens/privacy_policy_screen.dart';
import 'features/admin/screens/admin_dashboard_screen.dart';

class _AuthRouteObserver extends NavigatorObserver {
  String? currentRouteName;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    currentRouteName = route.settings.name;
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    currentRouteName = newRoute?.settings.name;
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    currentRouteName = previousRoute?.settings.name;
  }
}

class VertexDocsApp extends StatefulWidget {
  final Locale? initialLocale;

  const VertexDocsApp({super.key, this.initialLocale});

  @override
  State<VertexDocsApp> createState() => _VertexDocsAppState();
}

class _VertexDocsAppState extends State<VertexDocsApp> {
  final _AuthRouteObserver _routeObserver = _AuthRouteObserver();
  bool _isRedirectingToLogin = false;

  @override
  void dispose() {
    AuthProvider.onUserLoggedOut = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
        ChangeNotifierProvider(
          create: (_) => LocaleProvider(initialLocale: widget.initialLocale),
        ),
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => DocumentProvider()),
        ChangeNotifierProvider(create: (_) => DocumentSearchProvider()),
        ChangeNotifierProvider(create: (_) => ToolSearchProvider()),
        ChangeNotifierProvider(create: (_) => SubscriptionProvider()),
        ChangeNotifierProvider(create: (_) => AiAssistantProvider()),
        ChangeNotifierProvider(create: (_) => PaymentProvider()),
      ],
      child: Builder(
        builder: (appContext) {
          AuthProvider.onUserLoggedOut = () {
            if (!appContext.mounted) return;
            appContext.read<DocumentProvider>().clear();
            appContext.read<DocumentSearchProvider>().clear();
            appContext.read<SubscriptionProvider>().clear();
            appContext.read<AiAssistantProvider>().clear();
            appContext.read<PaymentProvider>().clear();

            if (!_isRedirectingToLogin &&
                _routeObserver.currentRouteName != '/login') {
              _isRedirectingToLogin = true;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                try {
                  if (!mounted) return;
                  if (_routeObserver.currentRouteName == '/login') return;
                  final nav =
                      ExternalPdfIntentService.navigatorKey.currentState;
                  if (nav != null && nav.mounted) {
                    nav.pushNamedAndRemoveUntil('/login', (_) => false);
                  }
                } finally {
                  _isRedirectingToLogin = false;
                }
              });
            }
          };
          return Consumer<LocaleProvider>(
            builder: (context, localeProvider, child) {
              return MaterialApp(
                navigatorKey: ExternalPdfIntentService.navigatorKey,
                navigatorObservers: [_routeObserver],
                title: 'Vertex Docs',
                debugShowCheckedModeBanner: false,
                theme: AppTheme.lightTheme,
                themeMode: ThemeMode.light,
                locale: localeProvider.locale,
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                initialRoute: '/',
                routes: {
                  '/': (context) => const SplashScreen(),
                  '/login': (context) => const LoginScreen(),
                  '/register': (context) => const RegisterScreen(),
                  '/forgot_password': (context) => const ForgotPasswordScreen(),
                  '/dashboard': (context) => const DashboardScreen(),
                  '/documents': (context) => const DocumentsScreen(),
                  '/editor': (context) => const WordEditorScreen(),
                  '/upload': (context) => const UploadDocumentScreen(),
                  '/pdf_tools': (context) => const PdfToolsScreen(),
                  '/vertex_ai': (context) => const VertexAiDashboardScreen(),
                  '/ai_chat': (context) => const AiChatScreen(),
                  '/subscription/upgrade': (context) =>
                      const UpgradeToProScreen(),
                  '/subscription/compare': (context) =>
                      const ComparePlansScreen(),
                  '/subscription/manage': (context) =>
                      const ManageSubscriptionScreen(),
                  '/subscription/expired': (context) =>
                      const SubscriptionExpiredScreen(),
                  '/payments/history': (context) =>
                      const PaymentHistoryScreen(),
                  '/legal/terms': (context) => const TermsOfServiceScreen(),
                  '/legal/privacy': (context) => const PrivacyPolicyScreen(),
                  '/admin': (context) => const AdminDashboardScreen(),
                },
              );
            },
          );
        },
      ),
    );
  }
}
