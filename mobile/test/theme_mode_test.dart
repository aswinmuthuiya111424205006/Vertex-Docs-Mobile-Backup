import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vertexdoxs/core/constants/app_constants.dart';
import 'package:vertexdoxs/core/storage/preference_storage.dart';
import 'package:vertexdoxs/core/theme/theme_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
  });

  group('PreferenceStorage Theme Persistence Tests', () {
    test('Defaults to ThemeMode.system when no preference is saved', () async {
      SharedPreferences.setMockInitialValues({});
      final mode = await PreferenceStorage.getThemeMode();
      expect(mode, ThemeMode.system);
    });

    test('Persists and retrieves ThemeMode.light', () async {
      await PreferenceStorage.setThemeMode(ThemeMode.light);
      final mode = await PreferenceStorage.getThemeMode();
      expect(mode, ThemeMode.light);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(AppConstants.keyThemeMode), 'light');
    });

    test('Persists and retrieves ThemeMode.dark', () async {
      await PreferenceStorage.setThemeMode(ThemeMode.dark);
      final mode = await PreferenceStorage.getThemeMode();
      expect(mode, ThemeMode.dark);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(AppConstants.keyThemeMode), 'dark');
    });

    test('Persists and retrieves ThemeMode.system', () async {
      await PreferenceStorage.setThemeMode(ThemeMode.system);
      final mode = await PreferenceStorage.getThemeMode();
      expect(mode, ThemeMode.system);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(AppConstants.keyThemeMode), 'system');
    });
  });

  group('ThemeProvider Core State & Reactivity Tests', () {
    test('Initializes with passed initialMode synchronously without waiting', () {
      final provider = ThemeProvider(initialMode: ThemeMode.dark);
      expect(provider.themeMode, ThemeMode.dark);
      expect(provider.themeModeName, 'dark');
      expect(provider.isInitialized, true);
    });

    test('setThemeMode updates state, notifies listeners, and persists', () async {
      final provider = ThemeProvider(initialMode: ThemeMode.light);
      int notifyCount = 0;
      provider.addListener(() => notifyCount++);

      await provider.setThemeMode(ThemeMode.dark);
      expect(provider.themeMode, ThemeMode.dark);
      expect(provider.themeModeName, 'dark');
      expect(notifyCount, 1);

      // Verify persistence in SharedPreferences
      final savedMode = await PreferenceStorage.getThemeMode();
      expect(savedMode, ThemeMode.dark);
    });

    test('setThemeMode no-ops and does not notify if setting same mode', () async {
      final provider = ThemeProvider(initialMode: ThemeMode.dark);
      int notifyCount = 0;
      provider.addListener(() => notifyCount++);

      await provider.setThemeMode(ThemeMode.dark);
      expect(notifyCount, 0);
    });

    test('setThemeModeByName correctly parses string values', () async {
      final provider = ThemeProvider(initialMode: ThemeMode.system);

      await provider.setThemeModeByName('light');
      expect(provider.themeMode, ThemeMode.light);
      expect(provider.themeModeName, 'light');

      await provider.setThemeModeByName('DARK');
      expect(provider.themeMode, ThemeMode.dark);
      expect(provider.themeModeName, 'dark');

      await provider.setThemeModeByName('system');
      expect(provider.themeMode, ThemeMode.system);
      expect(provider.themeModeName, 'system');
    });

    test('Loads previously saved theme on asynchronous initialization', () async {
      await PreferenceStorage.setThemeMode(ThemeMode.dark);

      final provider = ThemeProvider();
      // Allow async _loadThemeMode to complete
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(provider.themeMode, ThemeMode.dark);
      expect(provider.themeModeName, 'dark');
      expect(provider.isInitialized, true);
    });
  });

  group('ThemeProvider Widget Tree Reactivity Tests', () {
    testWidgets('MaterialApp updates themeMode immediately when ThemeProvider changes', (tester) async {
      final themeProvider = ThemeProvider(initialMode: ThemeMode.light);

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: themeProvider,
          child: Consumer<ThemeProvider>(
            builder: (context, provider, _) {
              return MaterialApp(
                themeMode: provider.themeMode,
                theme: ThemeData.light(),
                darkTheme: ThemeData.dark(),
                home: Builder(
                  builder: (ctx) {
                    final isDark = Theme.of(ctx).brightness == Brightness.dark;
                    return Text(isDark ? 'DARK_MODE_ACTIVE' : 'LIGHT_MODE_ACTIVE');
                  },
                ),
              );
            },
          ),
        ),
      );

      expect(find.text('LIGHT_MODE_ACTIVE'), findsOneWidget);
      expect(find.text('DARK_MODE_ACTIVE'), findsNothing);

      // Switch to dark mode
      await themeProvider.setThemeMode(ThemeMode.dark);
      await tester.pumpAndSettle();

      expect(find.text('DARK_MODE_ACTIVE'), findsOneWidget);
      expect(find.text('LIGHT_MODE_ACTIVE'), findsNothing);

      // Switch to light mode
      await themeProvider.setThemeMode(ThemeMode.light);
      await tester.pumpAndSettle();

      expect(find.text('LIGHT_MODE_ACTIVE'), findsOneWidget);
      expect(find.text('DARK_MODE_ACTIVE'), findsNothing);
    });
  });
}
