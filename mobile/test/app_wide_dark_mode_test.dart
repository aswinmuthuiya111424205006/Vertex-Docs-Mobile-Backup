import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vertexdoxs/core/constants/app_colors.dart';
import 'package:vertexdoxs/core/localization/app_localizations.dart';
import 'package:vertexdoxs/core/localization/locale_provider.dart';
import 'package:vertexdoxs/core/theme/app_theme.dart';
import 'package:vertexdoxs/core/theme/theme_provider.dart';
import 'package:vertexdoxs/core/widgets/universal_operation_success_screen.dart';
import 'package:vertexdoxs/features/ai_assistant/providers/ai_assistant_provider.dart';
import 'package:vertexdoxs/features/ai_assistant/screens/ai_chat_screen.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/dashboard/screens/dashboard_screen.dart';
import 'package:vertexdoxs/features/documents/models/document_model.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/payments/providers/payment_provider.dart';
import 'package:vertexdoxs/features/pdf_intelligence/screens/pdf_translator_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/hwp_to_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/merge_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/pdf_tools_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/request_signatures_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/widgets/processing_progress_overlay.dart';
import 'package:vertexdoxs/features/profile/screens/account_settings_screen.dart';
import 'package:vertexdoxs/features/subscription/providers/subscription_provider.dart';

Widget _wrapWithLightApp({required Widget child}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => ThemeProvider()),
      ChangeNotifierProvider(
        create: (_) => LocaleProvider(initialLocale: const Locale('en')),
      ),
      ChangeNotifierProvider(create: (_) => AuthProvider()),
      ChangeNotifierProvider(create: (_) => DocumentProvider()),
      ChangeNotifierProvider(create: (_) => SubscriptionProvider()),
      ChangeNotifierProvider(create: (_) => AiAssistantProvider()),
      ChangeNotifierProvider(create: (_) => PaymentProvider()),
    ],
    child: Consumer2<ThemeProvider, LocaleProvider>(
      builder: (context, themeProvider, localeProvider, _) {
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          themeMode: themeProvider.themeMode,
          themeAnimationDuration: Duration.zero,
          locale: localeProvider.locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: child,
        );
      },
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('flutter_tts'),
          (call) async => 1,
        );
  });

  group('App-Wide Light Mode Theme & Enforcement', () {
    test('AppTheme.lightTheme uses Material 3 light brightness and white surfaces', () {
      final light = AppTheme.lightTheme;
      expect(light.brightness, equals(Brightness.light));
      expect(light.scaffoldBackgroundColor, equals(AppColors.background));
      expect(light.colorScheme.surface, equals(AppColors.surface));
      expect(light.colorScheme.primary, equals(AppColors.primary));
    });

    test('ThemeProvider permanently enforces ThemeMode.light', () async {
      SharedPreferences.setMockInitialValues({'vertex_theme_mode': 'dark'});
      final provider = ThemeProvider();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(provider.themeMode, equals(ThemeMode.light));
      expect(provider.themeModeName, equals('light'));
    });
  });

  group('App-Wide Light Mode Screen Rendering', () {
    final screens = <String, Widget Function()>{
      'home_dashboard': () => const DashboardScreen(),
      'ai_assistant': () => const AiChatScreen(),
      'pdf_tools': () => const PdfToolsScreen(),
      'hwp_to_pdf': () => const HwpToPdfScreen(),
      'merge_pdf': () => const MergePdfScreen(),
      'pdf_translator': () => const PdfTranslatorScreen(),
      'signature_requests': () => const RequestSignaturesScreen(),
      'settings': () => const AccountSettingsScreen(autoFetch: false),
      'processing_overlay': () => const Scaffold(
        body: ProcessingProgressOverlay(
          progress: 0.65,
          title: 'Processing PDF',
          currentStep: 'Applying Light Mode optimization...',
        ),
      ),
      'success_screen': () => UniversalOperationSuccessScreen(
        isFullScreen: true,
        operationName: 'Merge PDF',
        pageCount: 4,
        document: DocumentModel(
          id: 'doc_1',
          userId: 'u1',
          title: 'Merged Contract',
          fileName: 'merged_contract.pdf',
          mimeType: 'application/pdf',
          fileSizeBytes: 245760,
          syncStatus: SyncStatus.localOnly,
          createdAt: DateTime(2026, 11, 29),
          updatedAt: DateTime(2026, 11, 29),
        ),
      ),
    };

    for (final entry in screens.entries) {
      testWidgets(
        'Renders ${entry.key} in Light Mode without dark theme or overflow',
        (tester) async {
          tester.view.physicalSize = const Size(640, 1080);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);

          await tester.pumpWidget(_wrapWithLightApp(child: entry.value()));
          await tester.pump(const Duration(milliseconds: 300));
          expect(tester.takeException(), isNull);
          final ctx = tester.element(find.byType(Scaffold).first);
          expect(Theme.of(ctx).brightness, equals(Brightness.light));
          expect(AppColors.isDarkMode(ctx), isFalse);
        },
      );
    }
  });
}
