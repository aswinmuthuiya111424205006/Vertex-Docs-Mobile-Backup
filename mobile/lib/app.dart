import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'core/theme/app_theme.dart';
import 'features/auth/providers/auth_provider.dart';
import 'features/auth/screens/forgot_password_screen.dart';
import 'features/auth/screens/login_screen.dart';
import 'features/auth/screens/register_screen.dart';
import 'features/dashboard/screens/dashboard_screen.dart';
import 'features/documents/providers/document_provider.dart';
import 'features/documents/screens/documents_screen.dart';
import 'features/editor/screens/word_editor_screen.dart';
import 'features/pdf_tools/screens/pdf_tools_screen.dart';
import 'features/splash/screens/splash_screen.dart';
import 'features/subscription/providers/subscription_provider.dart';
import 'features/subscription/screens/compare_plans_screen.dart';
import 'features/subscription/screens/manage_subscription_screen.dart';
import 'features/subscription/screens/subscription_expired_screen.dart';
import 'features/subscription/screens/upgrade_to_pro_screen.dart';
import 'features/upload/screens/upload_document_screen.dart';

class VertexDocsApp extends StatelessWidget {
  const VertexDocsApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => DocumentProvider()),
        ChangeNotifierProvider(create: (_) => SubscriptionProvider()),
      ],
      child: MaterialApp(
        title: 'Vertex Docs',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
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
          '/subscription/upgrade': (context) => const UpgradeToProScreen(),
          '/subscription/compare': (context) => const ComparePlansScreen(),
          '/subscription/manage': (context) => const ManageSubscriptionScreen(),
          '/subscription/expired': (context) => const SubscriptionExpiredScreen(),
        },
      ),
    );
  }
}
