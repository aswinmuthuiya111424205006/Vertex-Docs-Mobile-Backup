import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vertexdoxs/core/constants/app_constants.dart';
import 'package:vertexdoxs/core/localization/app_localizations.dart';
import 'package:vertexdoxs/core/localization/locale_provider.dart';
import 'package:vertexdoxs/core/storage/preference_storage.dart';
import 'package:vertexdoxs/core/theme/app_theme.dart';
import 'package:vertexdoxs/core/theme/theme_provider.dart';
import 'package:vertexdoxs/features/ai_assistant/providers/ai_assistant_provider.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/payments/providers/payment_provider.dart';
import 'package:vertexdoxs/features/profile/screens/account_settings_screen.dart';
import 'package:vertexdoxs/features/subscription/providers/subscription_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    PreferenceStorage.resetForTesting();
    SharedPreferences.setMockInitialValues({});
  });

  Widget buildTestableWidget({
    required ThemeProvider themeProvider,
    required LocaleProvider localeProvider,
  }) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: themeProvider),
        ChangeNotifierProvider.value(value: localeProvider),
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => DocumentProvider()),
        ChangeNotifierProvider(create: (_) => SubscriptionProvider()),
        ChangeNotifierProvider(create: (_) => AiAssistantProvider()),
        ChangeNotifierProvider(create: (_) => PaymentProvider()),
      ],
      child: Consumer2<ThemeProvider, LocaleProvider>(
        builder: (context, theme, locale, _) {
          return MaterialApp(
            locale: locale.locale,
            themeMode: theme.themeMode,
            theme: AppTheme.lightTheme,
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: const AccountSettingsScreen(autoFetch: false),
          );
        },
      ),
    );
  }

  group('Language Selector UI & Persistence Tests', () {
    testWidgets('Renders Language selector in Account Preferences (Light Mode)', (tester) async {
      final themeProvider = ThemeProvider();
      final localeProvider = LocaleProvider(initialLocale: const Locale('en'));

      await tester.pumpWidget(buildTestableWidget(
        themeProvider: themeProvider,
        localeProvider: localeProvider,
      ));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();

      expect(find.text('App Language'), findsOneWidget);
      expect(find.byIcon(Icons.language_rounded), findsOneWidget);
      // Confirm no Theme Mode selector remains
      expect(find.text('Theme Mode'), findsNothing);
      expect(find.text('Dark Mode'), findsNothing);
      expect(find.text('System Theme'), findsNothing);
    });

    testWidgets('Switching Language to Tamil (ta) updates MaterialApp locale and persists', (tester) async {
      final themeProvider = ThemeProvider();
      final localeProvider = LocaleProvider(initialLocale: const Locale('en'));

      await tester.pumpWidget(buildTestableWidget(
        themeProvider: themeProvider,
        localeProvider: localeProvider,
      ));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();

      expect(localeProvider.languageCode, 'en');

      await localeProvider.setLanguageCode('ta');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();

      expect(localeProvider.languageCode, 'ta');
      expect(localeProvider.currentLanguageName, 'தமிழ் (Tamil)');
      expect(find.text('பயன்பாட்டு மொழி'), findsOneWidget);

      final savedCode = await PreferenceStorage.getLanguageCode();
      expect(savedCode, 'ta');
    });

    testWidgets('Switching Language to Hindi (hi) updates MaterialApp locale and persists', (tester) async {
      final themeProvider = ThemeProvider();
      final localeProvider = LocaleProvider(initialLocale: const Locale('en'));

      await tester.pumpWidget(buildTestableWidget(
        themeProvider: themeProvider,
        localeProvider: localeProvider,
      ));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();

      await localeProvider.setLanguageCode('hi');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();

      expect(localeProvider.languageCode, 'hi');
      expect(localeProvider.currentLanguageName, 'हिन्दी (Hindi)');
      expect(find.text('ऐप की भाषा'), findsOneWidget);

      final savedCode = await PreferenceStorage.getLanguageCode();
      expect(savedCode, 'hi');
    });

    testWidgets('Simulated app restart restores saved Tamil language', (tester) async {
      PreferenceStorage.resetForTesting();
      SharedPreferences.setMockInitialValues({
        AppConstants.keyLanguageCode: 'ta',
      });

      final loadedCode = await PreferenceStorage.getLanguageCode();
      expect(loadedCode, 'ta');

      final freshLocaleProvider = LocaleProvider(initialLocale: Locale(loadedCode));
      expect(freshLocaleProvider.languageCode, 'ta');
      expect(freshLocaleProvider.currentLanguageName, 'தமிழ் (Tamil)');
    });
  });
}
