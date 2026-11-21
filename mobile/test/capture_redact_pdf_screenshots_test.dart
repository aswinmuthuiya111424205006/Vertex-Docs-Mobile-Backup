import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import 'package:vertexdoxs/core/localization/app_localizations.dart';
import 'package:vertexdoxs/core/localization/locale_provider.dart';
import 'package:vertexdoxs/core/theme/app_theme.dart';
import 'package:vertexdoxs/core/theme/theme_provider.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/redact_pdf_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late File samplePdf;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('vertex_redact_shot_test_');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async {
        return tempDir.path;
      },
    );

    final doc = sf.PdfDocument();
    final page = doc.pages.add();
    page.graphics.drawString(
      'Confidential Executive Agreement 2026\nAccount Number: 9876-5432-1098\nClient: Jane Doe',
      sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
      bounds: const Rect.fromLTWH(20, 20, 400, 200),
    );
    samplePdf = File('${tempDir.path}/confidential_agreement.pdf')
      ..writeAsBytesSync(await doc.save());
    doc.dispose();
  });

  tearDown(() async {
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  testWidgets('Capture Redact PDF screen with JM Doxs Green UI', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final outDir = Directory(r'C:\Users\aswin\.gemini\antigravity\brain\0eb76e04-b0b2-4ab6-b382-c03f64ce9ebe');
    if (!outDir.existsSync()) {
      outDir.createSync(recursive: true);
    }

    final repaintKey = GlobalKey();
    final localeProvider = LocaleProvider(initialLocale: const Locale('en'));
    final themeProvider = ThemeProvider(initialMode: ThemeMode.light);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: themeProvider),
          ChangeNotifierProvider.value(value: localeProvider),
          ChangeNotifierProvider(create: (_) => AuthProvider()),
          ChangeNotifierProvider(create: (_) => DocumentProvider()),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: RepaintBoundary(
            key: repaintKey,
            child: RedactPdfScreen(
              initialFile: samplePdf,
              initialFileName: 'confidential_agreement.pdf',
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    // Type in search query so the UI shows active state
    await tester.enterText(find.byType(TextField), 'Confidential');
    await tester.pumpAndSettle();

    await tester.runAsync(() async {
      final boundary = repaintKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      final bytes = byteData!.buffer.asUint8List();
      final shotFile = File('${outDir.path}\\jm_doxs_redact_pdf_green_ui.png');
      await shotFile.writeAsBytes(bytes);
    });
  });
}
