import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vertexdoxs/core/constants/app_constants.dart';
import 'package:vertexdoxs/core/localization/app_localizations.dart';
import 'package:vertexdoxs/core/localization/locale_provider.dart';
import 'package:vertexdoxs/core/storage/preference_storage.dart';
import 'package:vertexdoxs/core/theme/theme_provider.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/profile/screens/edit_profile_screen.dart';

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
      ],
      child: Consumer2<ThemeProvider, LocaleProvider>(
        builder: (context, theme, locale, _) {
          return MaterialApp(
            locale: locale.locale,
            themeMode: theme.themeMode,
            theme: ThemeData.light(),
            darkTheme: ThemeData.dark(),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: const EditProfileScreen(autoFetch: false),
          );
        },
      ),
    );
  }

  group('Language Selector UI & Persistence Tests', () {
    testWidgets('Renders Language selector dropdown in Application Preferences', (tester) async {
      final themeProvider = ThemeProvider(initialMode: ThemeMode.light);
      final localeProvider = LocaleProvider(initialLocale: const Locale('en'));

      await tester.pumpWidget(buildTestableWidget(
        themeProvider: themeProvider,
        localeProvider: localeProvider,
      ));
      // Advance timers to let offline profile fetch complete and remove loader
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();

      // Verify that Language selector title renders
      expect(find.text('App Language'), findsOneWidget);
      expect(find.byIcon(Icons.language_rounded), findsOneWidget);
    });

    testWidgets('Switching Language to Tamil (ta) updates MaterialApp locale and persists', (tester) async {
      final themeProvider = ThemeProvider(initialMode: ThemeMode.light);
      final localeProvider = LocaleProvider(initialLocale: const Locale('en'));

      await tester.pumpWidget(buildTestableWidget(
        themeProvider: themeProvider,
        localeProvider: localeProvider,
      ));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();

      expect(localeProvider.languageCode, 'en');

      // Programmatically switch via provider as the selector does
      await localeProvider.setLanguageCode('ta');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();

      expect(localeProvider.languageCode, 'ta');
      expect(localeProvider.currentLanguageName, 'தமிழ் (Tamil)');

      // Check that UI translated the label to Tamil
      expect(find.text('பயன்பாட்டு மொழி'), findsOneWidget);

      // Verify persistence in SharedPreferences
      final savedCode = await PreferenceStorage.getLanguageCode();
      expect(savedCode, 'ta');
    });

    testWidgets('Switching Language to Hindi (hi) updates MaterialApp locale and persists', (tester) async {
      final themeProvider = ThemeProvider(initialMode: ThemeMode.light);
      final localeProvider = LocaleProvider(initialLocale: const Locale('en'));

      await tester.pumpWidget(buildTestableWidget(
        themeProvider: themeProvider,
        localeProvider: localeProvider,
      ));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();

      // Switch to Hindi
      await localeProvider.setLanguageCode('hi');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();

      expect(localeProvider.languageCode, 'hi');
      expect(localeProvider.currentLanguageName, 'हिन्दी (Hindi)');

      // Check that UI translated the label to Hindi
      expect(find.text('ऐप की भाषा'), findsOneWidget);

      // Verify persistence in SharedPreferences
      final savedCode = await PreferenceStorage.getLanguageCode();
      expect(savedCode, 'hi');
    });

    testWidgets('Simulated app restart restores saved Tamil language', (tester) async {
      PreferenceStorage.resetForTesting();
      SharedPreferences.setMockInitialValues({
        AppConstants.keyLanguageCode: 'ta',
      });

      // Restart: Create fresh LocaleProvider which loads from storage
      final loadedCode = await PreferenceStorage.getLanguageCode();
      expect(loadedCode, 'ta');

      final freshLocaleProvider = LocaleProvider(initialLocale: Locale(loadedCode));
      expect(freshLocaleProvider.languageCode, 'ta');
      expect(freshLocaleProvider.currentLanguageName, 'தமிழ் (Tamil)');
    });

    testWidgets('Language selector works across both Light and Dark themes without issue', (tester) async {
      final themeProvider = ThemeProvider(initialMode: ThemeMode.dark);
      final localeProvider = LocaleProvider(initialLocale: const Locale('ta'));

      await tester.pumpWidget(buildTestableWidget(
        themeProvider: themeProvider,
        localeProvider: localeProvider,
      ));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();

      expect(find.text('பயன்பாட்டு மொழி'), findsOneWidget);

      // Switch to English in dark mode
      await localeProvider.setLanguageCode('en');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();

      expect(find.text('App Language'), findsOneWidget);
    });
  });
}
