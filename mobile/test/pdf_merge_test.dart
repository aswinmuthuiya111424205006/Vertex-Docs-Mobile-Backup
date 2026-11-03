import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/core/utils/file_utils.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/merge_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/widgets/pdf_source_selection_sheet.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('FileUtils PDF Page Count Inspection', () {
    test('Correctly estimates page count from /Count in PDF catalog', () {
      final syntheticPdf = '''
%PDF-1.4
1 0 obj
<<
  /Type /Catalog
  /Pages 2 0 R
>>
endobj
2 0 obj
<<
  /Type /Pages
  /Kids [ 3 0 R 4 0 R 5 0 R ]
  /Count 3
>>
endobj
%%EOF
''';
      final bytes = latin1.encode(syntheticPdf);
      final count = FileUtils.estimatePdfPageCount(bytes);
      expect(count, equals(3));
    });

    test('Correctly counts /Type /Page objects if /Count is absent', () {
      final syntheticPdf = '''
%PDF-1.4
1 0 obj
<< /Type /Page /Parent 2 0 R >>
endobj
2 0 obj
<< /Type /Page /Parent 2 0 R >>
endobj
%%EOF
''';
      final bytes = latin1.encode(syntheticPdf);
      final count = FileUtils.estimatePdfPageCount(bytes);
      expect(count, equals(2));
    });

    test('Returns null on non-PDF or empty byte stream', () {
      final bytes = utf8.encode('Hello World');
      final count = FileUtils.estimatePdfPageCount(bytes);
      expect(count, isNull);
    });
  });

  group('Syncfusion On-Device PDF Merge Verification', () {
    test('Generates and merges 2 PDFs into a single document on-device', () async {
      // 1. Create first test PDF with 2 pages
      final sf.PdfDocument doc1 = sf.PdfDocument();
      doc1.pages.add().graphics.drawString(
            'Page 1 of Doc 1',
            sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
          );
      doc1.pages.add().graphics.drawString(
            'Page 2 of Doc 1',
            sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
          );
      final List<int> bytes1 = await doc1.save();
      doc1.dispose();

      // 2. Create second test PDF with 1 page
      final sf.PdfDocument doc2 = sf.PdfDocument();
      doc2.pages.add().graphics.drawString(
            'Page 1 of Doc 2',
            sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
          );
      final List<int> bytes2 = await doc2.save();
      doc2.dispose();

      // 3. Merge doc1 and doc2 using template copying
      final sf.PdfDocument mergedDoc = sf.PdfDocument();
      mergedDoc.pageSettings.margins.all = 0;

      for (final inputBytes in [bytes1, bytes2]) {
        final sf.PdfDocument source = sf.PdfDocument(inputBytes: inputBytes);
        for (int i = 0; i < source.pages.count; i++) {
          final sf.PdfPage sourcePage = source.pages[i];
          final sf.PdfTemplate template = sourcePage.createTemplate();

          final sf.PdfSection section = mergedDoc.sections!.add();
          section.pageSettings.margins.all = 0;
          section.pageSettings.size = sourcePage.size;

          final sf.PdfPage newPage = section.pages.add();
          newPage.graphics.drawPdfTemplate(
            template,
            const Offset(0, 0),
            sourcePage.size,
          );
        }
        source.dispose();
      }

      final List<int> mergedBytes = await mergedDoc.save();
      mergedDoc.dispose();

      // 4. Verify merged output has 3 pages
      final sf.PdfDocument verifyDoc = sf.PdfDocument(inputBytes: mergedBytes);
      expect(verifyDoc.pages.count, equals(3));
      verifyDoc.dispose();
    });
  });

  group('MergePdfScreen Free User Access UI Tests', () {
    testWidgets('FREE user opens Merge PDF without cloud subscription restriction', (
      WidgetTester tester,
    ) async {
      final docProvider = DocumentProvider();
      // Ensure FREE user tier
      docProvider.updateSubscriptionStatus(false, 'FREE');

      await tester.pumpWidget(
        MaterialApp(
          home: MultiProvider(
            providers: [
              ChangeNotifierProvider<DocumentProvider>.value(value: docProvider),
              ChangeNotifierProvider<AuthProvider>(create: (_) => AuthProvider()),
            ],
            child: const MergePdfScreen(),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Verify Merge PDF screen opens with zero subscription restrictions
      expect(find.text('Merge PDF'), findsOneWidget);
      expect(find.text('Select PDF Files to Combine'), findsOneWidget);
      expect(find.text('Choose PDF Documents'), findsOneWidget);

      // Verify subscription warning is ABSENT
      expect(
        find.text(
          'Cloud Vault is available with a subscription. Upgrade your plan to access cloud storage.',
        ),
        findsNothing,
      );

      // Verify offline/local privacy badge is displayed
      expect(
        find.text(
          'Local document processing: Works offline without subscription or cloud quota.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('PdfSourceSelectionSheet renders Local Vault and Browse Phone Files options', (
      WidgetTester tester,
    ) async {
      final docProvider = DocumentProvider();

      await tester.pumpWidget(
        MaterialApp(
          home: MultiProvider(
            providers: [
              ChangeNotifierProvider<DocumentProvider>.value(value: docProvider),
              ChangeNotifierProvider<AuthProvider>(create: (_) => AuthProvider()),
            ],
            child: const Scaffold(
              body: PdfSourceSelectionSheet(),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Vertex Docs Local Vault'), findsOneWidget);
      expect(find.text('Browse Phone Files'), findsOneWidget);
      expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);
      expect(find.byIcon(Icons.phone_android_rounded), findsOneWidget);
    });
  });
}
