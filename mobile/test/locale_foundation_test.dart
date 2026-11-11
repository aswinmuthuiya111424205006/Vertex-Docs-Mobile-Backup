import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vertexdoxs/core/constants/app_constants.dart';
import 'package:vertexdoxs/core/localization/app_localizations.dart';
import 'package:vertexdoxs/core/localization/locale_provider.dart';
import 'package:vertexdoxs/core/storage/preference_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
  });

  group('PreferenceStorage Language Persistence Tests', () {
    test('Defaults to "en" when no language is saved', () async {
      SharedPreferences.setMockInitialValues({});
      final code = await PreferenceStorage.getLanguageCode();
      expect(code, 'en');
    });

    test('Persists and retrieves Tamil ("ta") language code', () async {
      await PreferenceStorage.setLanguageCode('ta');
      final code = await PreferenceStorage.getLanguageCode();
      expect(code, 'ta');

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(AppConstants.keyLanguageCode), 'ta');
    });

    test('Persists and retrieves Hindi ("hi") language code', () async {
      await PreferenceStorage.setLanguageCode('hi');
      final code = await PreferenceStorage.getLanguageCode();
      expect(code, 'hi');

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(AppConstants.keyLanguageCode), 'hi');
    });
  });

  group('LocaleProvider Core State & Reactivity Tests', () {
    test('Initializes with passed initialLocale synchronously', () {
      final provider = LocaleProvider(initialLocale: const Locale('ta'));
      expect(provider.locale.languageCode, 'ta');
      expect(provider.languageCode, 'ta');
      expect(provider.isInitialized, true);
      expect(provider.currentLanguageName, 'தமிழ் (Tamil)');
    });

    test('setLanguageCode updates state, notifies listeners, and persists', () async {
      final provider = LocaleProvider(initialLocale: const Locale('en'));
      int notifyCount = 0;
      provider.addListener(() => notifyCount++);

      await provider.setLanguageCode('hi');
      expect(provider.languageCode, 'hi');
      expect(provider.currentLanguageName, 'हिन्दी (Hindi)');
      expect(notifyCount, 1);

      // Verify persistence
      final savedCode = await PreferenceStorage.getLanguageCode();
      expect(savedCode, 'hi');
    });

    test('setLanguageCode no-ops if setting identical language', () async {
      final provider = LocaleProvider(initialLocale: const Locale('hi'));
      int notifyCount = 0;
      provider.addListener(() => notifyCount++);

      await provider.setLanguageCode('hi');
      expect(notifyCount, 0);
    });
  });

  group('AppLocalizations Dictionaries & Delegates Tests', () {
    test('Supports English, Tamil, and Hindi locales', () {
      expect(AppLocalizations.supportedLocales.map((l) => l.languageCode), containsAll(['en', 'ta', 'hi']));
      expect(AppLocalizations.delegate.isSupported(const Locale('en')), isTrue);
      expect(AppLocalizations.delegate.isSupported(const Locale('ta')), isTrue);
      expect(AppLocalizations.delegate.isSupported(const Locale('hi')), isTrue);
      expect(AppLocalizations.delegate.isSupported(const Locale('fr')), isFalse);
    });

    test('Resolves localized strings accurately across languages', () {
      final en = AppLocalizations(const Locale('en'));
      final ta = AppLocalizations(const Locale('ta'));
      final hi = AppLocalizations(const Locale('hi'));

      // Check Dashboard / Documents / Navigation
      expect(en.tabDocuments, 'Documents');
      expect(ta.tabDocuments, 'ஆவணங்கள்');
      expect(hi.tabDocuments, 'दस्तावेज़');

      // Check Actions
      expect(en.save, 'Save');
      expect(ta.save, 'சேமி');
      expect(hi.save, 'सहेजें');

      // Check Preferences
      expect(en.appLanguage, 'App Language');
      expect(ta.appLanguage, 'பயன்பாட்டு மொழி');
      expect(hi.appLanguage, 'ऐप की भाषा');
    });

    testWidgets('MaterialApp updates localized strings immediately when LocaleProvider changes', (tester) async {
      final localeProvider = LocaleProvider(initialLocale: const Locale('en'));

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: localeProvider,
          child: Consumer<LocaleProvider>(
            builder: (context, provider, _) {
              return MaterialApp(
                locale: provider.locale,
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                home: Builder(
                  builder: (ctx) {
                    return Text(ctx.l10n.tabDocuments);
                  },
                ),
              );
            },
          ),
        ),
      );

      expect(find.text('Documents'), findsOneWidget);

      // Switch to Tamil
      await localeProvider.setLanguageCode('ta');
      await tester.pumpAndSettle();

      expect(find.text('ஆவணங்கள்'), findsOneWidget);
      expect(find.text('Documents'), findsNothing);

      // Switch to Hindi
      await localeProvider.setLanguageCode('hi');
      await tester.pumpAndSettle();

      expect(find.text('दस्तावेज़'), findsOneWidget);
      expect(find.text('ஆவணங்கள்'), findsNothing);
    });
  });
}
