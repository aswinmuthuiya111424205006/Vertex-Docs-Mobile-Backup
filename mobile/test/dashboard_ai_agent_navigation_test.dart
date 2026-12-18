import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vertexdoxs/core/localization/app_localizations.dart';
import 'package:vertexdoxs/core/localization/locale_provider.dart';
import 'package:vertexdoxs/core/theme/app_theme.dart';
import 'package:vertexdoxs/core/theme/theme_provider.dart';
import 'package:vertexdoxs/features/ai_assistant/providers/ai_assistant_provider.dart';
import 'package:vertexdoxs/features/ai_assistant/screens/vertex_ai_dashboard_screen.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/dashboard/screens/dashboard_screen.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/subscription/providers/subscription_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
    'DashboardScreen displays 5 bottom navigation tabs including AI Agent',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ChangeNotifierProvider(
              create: (_) => LocaleProvider(initialLocale: const Locale('en')),
            ),
            ChangeNotifierProvider(create: (_) => AuthProvider()),
            ChangeNotifierProvider(create: (_) => DocumentProvider()),
            ChangeNotifierProvider(create: (_) => AiAssistantProvider()),
            ChangeNotifierProvider(create: (_) => SubscriptionProvider()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const DashboardScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      // Check bottom navigation destinations
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('AI Agent'), findsOneWidget);
      expect(find.text('Create'), findsOneWidget);
      expect(find.text('Tools'), findsOneWidget);
      expect(find.text('Profile'), findsOneWidget);

      // Switch to AI Agent tab (Index 1)
      await tester.tap(find.text('AI Agent'));
      await tester.pump(const Duration(milliseconds: 100));

      // Check that VertexAiDashboardScreen is displayed
      expect(find.byType(VertexAiDashboardScreen), findsOneWidget);
      expect(find.text('JM Vertex Docs AI'), findsWidgets);
      expect(find.text('Intelligent document assistant'), findsOneWidget);
    },
  );
}
