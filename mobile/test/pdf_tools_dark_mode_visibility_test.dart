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

Widget _wrapApp(Widget child, {ThemeMode themeMode = ThemeMode.dark}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider(
        create: (_) => ThemeProvider(initialMode: themeMode),
      ),
      ChangeNotifierProvider(
        create: (_) => LocaleProvider(initialLocale: const Locale('en')),
      ),
      ChangeNotifierProvider(create: (_) => AuthProvider()),
      ChangeNotifierProvider(create: (_) => DocumentProvider()),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: themeMode,
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: child,
    ),
  );
}

Widget _wrapDarkApp(Widget child) => _wrapApp(child, themeMode: ThemeMode.dark);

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
    tempDir = Directory.systemTemp.createTempSync('pdf_tools_dark_vis_');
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

  testWidgets('SplitBySizeScreen dark mode input & text visibility', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(640, 1280);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      _wrapDarkApp(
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
    expect(textField.style?.color, equals(AppColors.darkTextPrimary));
    expect(textField.cursorColor, equals(AppColors.darkPrimary));
    expect(textField.decoration?.fillColor, equals(AppColors.darkSurfaceMuted));
    expect(
      textField.decoration?.labelStyle?.color,
      equals(AppColors.darkTextSecondary),
    );
    expect(
      textField.decoration?.suffixStyle?.color,
      equals(AppColors.darkPrimary),
    );

    // Enter custom target size, dismiss keyboard, and re-focus
    await tester.tap(fieldFinder);
    await tester.enterText(fieldFinder, '3.5');
    await tester.pump();
    expect(find.text('3.5'), findsOneWidget);

    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await tester.tap(fieldFinder);
    await tester.pump();
    expect(find.text('3.5'), findsOneWidget);

    expect(find.text('Page Distribution Preview'), findsOneWidget);
    expect(find.text('Current Document Size'), findsOneWidget);
    expect(find.text('Total Pages'), findsOneWidget);
    expect(find.text('Average Page Weight'), findsOneWidget);
  });

  testWidgets(
    'ExtractPagesScreen dark mode range input, error, and button contrast',
    (tester) async {
      tester.view.physicalSize = const Size(640, 1280);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        _wrapDarkApp(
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
      expect(rangeField.style?.color, equals(AppColors.darkTextPrimary));
      expect(rangeField.cursorColor, equals(AppColors.darkPrimary));
      expect(
        rangeField.decoration?.fillColor,
        equals(AppColors.darkSurfaceMuted),
      );
      expect(
        rangeField.decoration?.hintStyle?.color,
        equals(AppColors.darkTextSecondary),
      );

      // Initially no pages selected -> disabled bottom button
      expect(find.text('Select at least 1 page to extract'), findsOneWidget);

      // Enter valid range "1-3" -> enabled bottom button
      await tester.tap(rangeFieldFinder);
      await tester.enterText(rangeFieldFinder, '1-3');
      await tester.pump();
      expect(find.text('1-3'), findsOneWidget);
      expect(find.text('Extract 3 Pages as New PDF'), findsOneWidget);

      // Dismiss and reopen keyboard
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await tester.tap(rangeFieldFinder);
      await tester.pump();
      expect(find.text('1-3'), findsOneWidget);

      // Enter "1,3,5"
      await tester.enterText(rangeFieldFinder, '1,3,5');
      await tester.pump();
      expect(find.text('1,3,5'), findsOneWidget);

      // Enter invalid page range -> error message in darkError (#FF5252)
      await tester.enterText(rangeFieldFinder, '999');
      await tester.pump();
      final errorFinder = find.byWidgetPredicate(
        (w) =>
            w is Text &&
            w.style?.color == AppColors.darkError &&
            (w.data ?? '').contains('exceeds'),
      );
      expect(errorFinder, findsOneWidget);
    },
  );

  testWidgets('ProtectPdfScreen dark mode password input & card contrast', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(640, 1280);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      _wrapDarkApp(
        ProtectPdfScreen(initialFile: tempPdf, initialFileName: 'sample.pdf'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.backgroundColor, equals(AppColors.darkBackground));

    final fields = tester
        .widgetList<TextField>(find.byType(TextField))
        .toList();
    expect(fields.length, greaterThanOrEqualTo(2));
    for (final tf in fields) {
      expect(tf.style?.color, equals(AppColors.darkTextPrimary));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'SplitPdfScreen & CompressPdfScreen & UploadDocumentScreen dark/light compatibility',
    (tester) async {
      tester.view.physicalSize = const Size(640, 1280);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      // SplitPdfScreen in dark mode
      await tester.pumpWidget(
        _wrapDarkApp(
          SplitPdfScreen(initialFile: tempPdf, initialFileName: 'sample.pdf'),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        equals(AppColors.darkBackground),
      );
      expect(tester.takeException(), isNull);

      // SplitPdfScreen in light mode preserves light background
      await tester.pumpWidget(
        _wrapApp(
          SplitPdfScreen(initialFile: tempPdf, initialFileName: 'sample.pdf'),
          themeMode: ThemeMode.light,
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        equals(AppColors.background),
      );
      expect(tester.takeException(), isNull);

      // CompressPdfScreen in dark mode
      await tester.pumpWidget(
        _wrapDarkApp(
          CompressPdfScreen(
            initialFile: tempPdf,
            initialFileName: 'sample.pdf',
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        equals(AppColors.darkBackground),
      );
      expect(tester.takeException(), isNull);

      // UploadDocumentScreen in dark mode
      await tester.pumpWidget(_wrapDarkApp(const UploadDocumentScreen()));
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        equals(AppColors.darkBackground),
      );
      expect(tester.takeException(), isNull);
    },
  );
}
