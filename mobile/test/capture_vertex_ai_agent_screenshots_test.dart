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
import 'package:vertexdoxs/features/ai_assistant/providers/ai_assistant_provider.dart';
import 'package:vertexdoxs/features/ai_assistant/screens/vertex_ai_dashboard_screen.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/models/document_model.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/subscription/providers/subscription_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('Capture Vertex AI Agent Screen in Light and Dark modes', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final outDir = Directory(r'C:\Users\aswin\.gemini\antigravity\brain\0eb76e04-b0b2-4ab6-b382-c03f64ce9ebe');
    if (!outDir.existsSync()) {
      outDir.createSync(recursive: true);
    }

    final sampleDoc = DocumentModel(
      id: 'doc_annual_report',
      title: 'Vertex_Annual_Report_2026',
      fileName: 'Vertex_Annual_Report_2026.pdf',
      mimeType: 'application/pdf',
      fileSizeBytes: 3450000,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    // --- 1. LIGHT MODE ---
    final lightKey = GlobalKey();
    final lightThemeProvider = ThemeProvider(initialMode: ThemeMode.light);
    final localeProvider = LocaleProvider(initialLocale: const Locale('en'));

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: lightThemeProvider),
          ChangeNotifierProvider.value(value: localeProvider),
          ChangeNotifierProvider(create: (_) => AuthProvider()),
          ChangeNotifierProvider(create: (_) => DocumentProvider()),
          ChangeNotifierProvider(create: (_) => AiAssistantProvider()),
          ChangeNotifierProvider(create: (_) => SubscriptionProvider()),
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
            child: VertexAiDashboardScreen(
              initialDocument: sampleDoc,
              animateHero: false,
            ),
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
      final lightFile = File('${outDir.path}\\vertex_ai_agent_light.png');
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
          ChangeNotifierProvider(create: (_) => AiAssistantProvider()),
          ChangeNotifierProvider(create: (_) => SubscriptionProvider()),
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
            child: VertexAiDashboardScreen(
              initialDocument: sampleDoc,
              animateHero: false,
            ),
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
      final darkFile = File('${outDir.path}\\vertex_ai_agent_dark.png');
      await darkFile.writeAsBytes(bytes);
    });
  });
}
