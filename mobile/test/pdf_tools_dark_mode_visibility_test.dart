import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/core/constants/app_colors.dart';
import 'package:vertexdoxs/core/localization/app_localizations.dart';
import 'package:vertexdoxs/core/localization/locale_provider.dart';
import 'package:vertexdoxs/core/theme/app_theme.dart';
import 'package:vertexdoxs/core/theme/theme_provider.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/compress_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/extract_pages_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/protect_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/split_by_size_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/split_pdf_screen.dart';
import 'package:vertexdoxs/features/upload/screens/upload_document_screen.dart';

Widget _wrapLightApp(Widget child) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => ThemeProvider()),
      ChangeNotifierProvider(
        create: (_) => LocaleProvider(initialLocale: const Locale('en')),
      ),
      ChangeNotifierProvider(create: (_) => AuthProvider()),
      ChangeNotifierProvider(create: (_) => DocumentProvider()),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      themeMode: ThemeMode.light,
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: child,
    ),
  );
}

File _createTempPdf(Directory dir, {int pages = 5}) {
  final doc = sf.PdfDocument();
  for (int i = 0; i < pages; i++) {
    final page = doc.pages.add();
    page.graphics.drawString(
      'Page ${i + 1}',
      sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 14),
    );
  }
  final file = File('${dir.path}${Platform.pathSeparator}sample.pdf');
  file.writeAsBytesSync(doc.saveSync(), flush: true);
  doc.dispose();
  return file;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late File tempPdf;

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('pdf_tools_light_vis_');
    tempPdf = _createTempPdf(tempDir, pages: 5);
  });

  tearDownAll(() {
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('SplitBySizeScreen light mode input & text visibility', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(640, 1280);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      _wrapLightApp(
        SplitBySizeScreen(initialFile: tempPdf, initialFileName: 'sample.pdf'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    final fieldFinder = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.labelText == 'Custom Target Size',
    );
    expect(fieldFinder, findsOneWidget);

    final textField = tester.widget<TextField>(fieldFinder);
    expect(textField.style?.color, equals(AppColors.text));
    expect(textField.cursorColor, equals(AppColors.primary));
    expect(textField.decoration?.fillColor, equals(AppColors.surfaceMuted));
    expect(
      textField.decoration?.labelStyle?.color,
      equals(AppColors.textSecondary),
    );
    expect(
      textField.decoration?.suffixStyle?.color,
      equals(AppColors.primary),
    );

    await tester.tap(fieldFinder);
    await tester.enterText(fieldFinder, '3.5');
    await tester.pump();
    expect(find.text('3.5'), findsOneWidget);

    expect(find.text('Page Distribution Preview'), findsOneWidget);
    expect(find.text('Current Document Size'), findsOneWidget);
    expect(find.text('Total Pages'), findsOneWidget);
    expect(find.text('Average Page Weight'), findsOneWidget);
  });

  testWidgets(
    'ExtractPagesScreen light mode range input, error, and button contrast',
    (tester) async {
      tester.view.physicalSize = const Size(640, 1280);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        _wrapLightApp(
          ExtractPagesScreen(
            initialFile: tempPdf,
            initialFileName: 'sample.pdf',
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 200));

      final rangeFieldFinder = find.byWidgetPredicate(
        (w) =>
            w is TextField && w.decoration?.labelText == 'Custom Page Ranges',
      );
      expect(rangeFieldFinder, findsOneWidget);

      final rangeField = tester.widget<TextField>(rangeFieldFinder);
      expect(rangeField.style?.color, equals(AppColors.text));
      expect(rangeField.cursorColor, equals(AppColors.primary));
      expect(
        rangeField.decoration?.fillColor,
        equals(AppColors.surfaceMuted),
      );

      expect(find.text('Select at least 1 page to extract'), findsOneWidget);

      await tester.tap(rangeFieldFinder);
      await tester.enterText(rangeFieldFinder, '1-3');
      await tester.pump();
      expect(find.text('1-3'), findsOneWidget);
      expect(find.text('Extract 3 Pages as New PDF'), findsOneWidget);

      await tester.enterText(rangeFieldFinder, '999');
      await tester.pump();
      final errorFinder = find.byWidgetPredicate(
        (w) =>
            w is Text &&
            w.style?.color == AppColors.error &&
            (w.data ?? '').contains('exceeds'),
      );
      expect(errorFinder, findsOneWidget);
    },
  );

  testWidgets('ProtectPdfScreen light mode password input & card contrast', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(640, 1280);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      _wrapLightApp(
        ProtectPdfScreen(initialFile: tempPdf, initialFileName: 'sample.pdf'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.backgroundColor, equals(AppColors.background));

    final fields = tester
        .widgetList<TextField>(find.byType(TextField))
        .toList();
    expect(fields.length, greaterThanOrEqualTo(2));
    for (final tf in fields) {
      expect(tf.style?.color, equals(AppColors.text));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'SplitPdfScreen, CompressPdfScreen & UploadDocumentScreen light mode visibility',
    (tester) async {
      tester.view.physicalSize = const Size(640, 1280);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        _wrapLightApp(
          SplitPdfScreen(initialFile: tempPdf, initialFileName: 'sample.pdf'),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        equals(AppColors.background),
      );
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        _wrapLightApp(
          CompressPdfScreen(
            initialFile: tempPdf,
            initialFileName: 'sample.pdf',
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        equals(AppColors.background),
      );
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(_wrapLightApp(const UploadDocumentScreen()));
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        equals(AppColors.background),
      );
      expect(tester.takeException(), isNull);
    },
  );
}
