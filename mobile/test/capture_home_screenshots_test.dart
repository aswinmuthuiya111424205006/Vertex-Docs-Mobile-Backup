import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vertexdoxs/core/localization/app_localizations.dart';
import 'package:vertexdoxs/core/localization/locale_provider.dart';
import 'package:vertexdoxs/core/theme/app_theme.dart';
import 'package:vertexdoxs/core/theme/theme_provider.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/dashboard/screens/dashboard_screen.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/profile/screens/account_settings_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('Capture Home screen in Light and Dark modes', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final outDir = Directory(r'C:\Users\aswin\.gemini\antigravity\brain\0eb76e04-b0b2-4ab6-b382-c03f64ce9ebe');
    if (!outDir.existsSync()) {
      outDir.createSync(recursive: true);
    }

    final localeProvider = LocaleProvider(initialLocale: const Locale('en'));

    // --- 1. LIGHT MODE ---
    final lightKey = GlobalKey();
    final lightThemeProvider = ThemeProvider(initialMode: ThemeMode.light);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: lightThemeProvider),
          ChangeNotifierProvider.value(value: localeProvider),
          ChangeNotifierProvider(create: (_) => AuthProvider()),
          ChangeNotifierProvider(create: (_) => DocumentProvider()),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: ThemeMode.light,
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: RepaintBoundary(
            key: lightKey,
            child: const DashboardScreen(),
          ),
        ),
      ),
    );

    await tester.pump(const Duration(milliseconds: 300));

    await tester.runAsync(() async {
      final boundary = lightKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      final bytes = byteData!.buffer.asUint8List();
      final lightFile = File('${outDir.path}\\jm_doxs_home_light.png');
      await lightFile.writeAsBytes(bytes);
    });

    // --- 2. DARK MODE ---
    final darkKey = GlobalKey();
    final darkThemeProvider = ThemeProvider(initialMode: ThemeMode.dark);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: darkThemeProvider),
          ChangeNotifierProvider.value(value: localeProvider),
          ChangeNotifierProvider(create: (_) => AuthProvider()),
          ChangeNotifierProvider(create: (_) => DocumentProvider()),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: ThemeMode.dark,
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: RepaintBoundary(
            key: darkKey,
            child: const DashboardScreen(),
          ),
        ),
      ),
    );

    await tester.pump(const Duration(milliseconds: 300));

    await tester.runAsync(() async {
      final boundary = darkKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      final bytes = byteData!.buffer.asUint8List();
      final darkFile = File('${outDir.path}\\jm_doxs_home_dark.png');
      await darkFile.writeAsBytes(bytes);
    });

    expect(File('${outDir.path}\\jm_doxs_home_light.png').existsSync(), isTrue);
    expect(File('${outDir.path}\\jm_doxs_home_dark.png').existsSync(), isTrue);
  });

  testWidgets('Capture Account Settings Theme Switcher in Light and Dark modes', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final outDir = Directory(r'C:\Users\aswin\.gemini\antigravity\brain\0eb76e04-b0b2-4ab6-b382-c03f64ce9ebe');
    final localeProvider = LocaleProvider(initialLocale: const Locale('en'));

    // --- 1. SETTINGS LIGHT MODE ---
    final lightKey = GlobalKey();
    final lightThemeProvider = ThemeProvider(initialMode: ThemeMode.light);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: lightThemeProvider),
          ChangeNotifierProvider.value(value: localeProvider),
          ChangeNotifierProvider(create: (_) => AuthProvider()),
          ChangeNotifierProvider(create: (_) => DocumentProvider()),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: ThemeMode.light,
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: RepaintBoundary(
            key: lightKey,
            child: const AccountSettingsScreen(),
          ),
        ),
      ),
    );

    await tester.pump(const Duration(milliseconds: 300));

    await tester.runAsync(() async {
      final boundary = lightKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      final bytes = byteData!.buffer.asUint8List();
      final lightFile = File('${outDir.path}\\jm_doxs_theme_settings_light.png');
      await lightFile.writeAsBytes(bytes);
    });

    // --- 2. SETTINGS DARK MODE ---
    final darkKey = GlobalKey();
    final darkThemeProvider = ThemeProvider(initialMode: ThemeMode.dark);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: darkThemeProvider),
          ChangeNotifierProvider.value(value: localeProvider),
          ChangeNotifierProvider(create: (_) => AuthProvider()),
          ChangeNotifierProvider(create: (_) => DocumentProvider()),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: ThemeMode.dark,
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: RepaintBoundary(
            key: darkKey,
            child: const AccountSettingsScreen(),
          ),
        ),
      ),
    );

    await tester.pump(const Duration(milliseconds: 300));

    await tester.runAsync(() async {
      final boundary = darkKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      final bytes = byteData!.buffer.asUint8List();
      final darkFile = File('${outDir.path}\\jm_doxs_theme_settings_dark.png');
      await darkFile.writeAsBytes(bytes);
    });

    expect(File('${outDir.path}\\jm_doxs_theme_settings_light.png').existsSync(), isTrue);
    expect(File('${outDir.path}\\jm_doxs_theme_settings_dark.png').existsSync(), isTrue);
  });
}
