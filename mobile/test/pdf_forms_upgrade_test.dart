import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/pdf_forms_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/services/local_pdf_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late File samplePlainPdf;
  late File sampleTextFormPdf;
  late File sampleChoiceFormPdf;
  late File sampleMultiPageFormPdf;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('vertex_forms_upgrade_test_');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async {
        return tempDir.path;
      },
    );

    // 1. Plain PDF without any form fields
    final docPlain = sf.PdfDocument();
    final pPlain = docPlain.pages.add();
    pPlain.graphics.drawString(
      'Plain PDF Document without any AcroForms.',
      sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
    );
    samplePlainPdf = File('${tempDir.path}/plain_doc.pdf');
    await samplePlainPdf.writeAsBytes(await docPlain.save());
    docPlain.dispose();

    // 2. Fillable PDF with Text and Multiline fields
    final docText = sf.PdfDocument();
    final pText = docText.pages.add();
    pText.graphics.drawString('Fillable Text Form', sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 14));

    final tfFirstName = sf.PdfTextBoxField(pText, 'first_name', const Rect.fromLTWH(50, 80, 180, 24));
    tfFirstName.text = 'John';
    docText.form.fields.add(tfFirstName);

    final tfLastName = sf.PdfTextBoxField(pText, 'last_name', const Rect.fromLTWH(50, 120, 180, 24));
    tfLastName.text = 'Doe';
    docText.form.fields.add(tfLastName);

    final tfComments = sf.PdfTextBoxField(pText, 'comments', const Rect.fromLTWH(50, 160, 250, 60));
    tfComments.multiline = true;
    tfComments.text = 'Initial multi-line comments.';
    docText.form.fields.add(tfComments);

    sampleTextFormPdf = File('${tempDir.path}/text_form.pdf');
    await sampleTextFormPdf.writeAsBytes(await docText.save());
    docText.dispose();

    // 3. PDF with Checkbox, Dropdown, and Radio Button fields
    final docChoice = sf.PdfDocument();
    final pChoice = docChoice.pages.add();
    pChoice.graphics.drawString('Choice Form', sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 14));

    final cbTerms = sf.PdfCheckBoxField(pChoice, 'agree_terms', const Rect.fromLTWH(50, 80, 20, 20));
    cbTerms.isChecked = false;
    docChoice.form.fields.add(cbTerms);

    final comboCountry = sf.PdfComboBoxField(pChoice, 'country', const Rect.fromLTWH(50, 120, 160, 26));
    comboCountry.items.add(sf.PdfListFieldItem('India', 'India'));
    comboCountry.items.add(sf.PdfListFieldItem('United States', 'United States'));
    comboCountry.items.add(sf.PdfListFieldItem('Germany', 'Germany'));
    comboCountry.selectedValue = 'United States';
    docChoice.form.fields.add(comboCountry);

    final radioPlan = sf.PdfRadioButtonListField(pChoice, 'subscription_plan');
    radioPlan.items.add(sf.PdfRadioButtonListItem('Basic', const Rect.fromLTWH(50, 160, 20, 20)));
    radioPlan.items.add(sf.PdfRadioButtonListItem('Pro', const Rect.fromLTWH(120, 160, 20, 20)));
    radioPlan.items.add(sf.PdfRadioButtonListItem('Enterprise', const Rect.fromLTWH(190, 160, 20, 20)));
    radioPlan.selectedValue = 'Basic';
    docChoice.form.fields.add(radioPlan);

    sampleChoiceFormPdf = File('${tempDir.path}/choice_form.pdf');
    await sampleChoiceFormPdf.writeAsBytes(await docChoice.save());
    docChoice.dispose();

    // 4. Multi-Page Interactive PDF with fields on each page
    final docMulti = sf.PdfDocument();
    final p1 = docMulti.pages.add();
    p1.graphics.drawString('Page 1 Content', sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12));
    final f1 = sf.PdfTextBoxField(p1, 'page_1_field', const Rect.fromLTWH(50, 100, 150, 24));
    f1.text = 'Page 1 Value';
    docMulti.form.fields.add(f1);

    final p2 = docMulti.pages.add();
    p2.graphics.drawString('Page 2 Content', sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12));
    final f2 = sf.PdfCheckBoxField(p2, 'page_2_check', const Rect.fromLTWH(50, 100, 20, 20));
    f2.isChecked = true;
    docMulti.form.fields.add(f2);

    final p3 = docMulti.pages.add();
    p3.graphics.drawString('Page 3 Content', sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12));
    final f3 = sf.PdfSignatureField(p3, 'page_3_signature', bounds: const Rect.fromLTWH(50, 100, 180, 50));
    docMulti.form.fields.add(f3);

    sampleMultiPageFormPdf = File('${tempDir.path}/multipage_form.pdf');
    await sampleMultiPageFormPdf.writeAsBytes(await docMulti.save());
    docMulti.dispose();
  });

  tearDown(() async {
    try {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    } catch (_) {}
  });

  Widget createTestApp(Widget screen) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => DocumentProvider()),
      ],
      child: MaterialApp(
        home: screen,
      ),
    );
  }

  group('PDF Forms Module Upgrade: Comprehensive Unit Tests', () {
    test('1. Normal PDF without form fields: inspects 0 fields and adds new form fields', () async {
      // Step A: Inspect plain document
      final inspect = await LocalPdfService.inspectFormFields(samplePlainPdf);
      expect(inspect.totalFields, equals(0));
      expect(inspect.fields, isEmpty);

      // Step B: Add newly designed fields to the normal PDF
      final newFields = [
        PdfFormFieldModel(
          name: 'user_full_name',
          type: PdfFormFieldType.text,
          value: 'Alex Rivera',
          pageNumber: 1,
          bounds: const Rect.fromLTWH(60, 120, 200, 28),
          isNewlyAdded: true,
        ),
        PdfFormFieldModel(
          name: 'terms_accepted',
          type: PdfFormFieldType.checkbox,
          value: true,
          pageNumber: 1,
          bounds: const Rect.fromLTWH(60, 170, 24, 24),
          isNewlyAdded: true,
        ),
      ];

      final result = await LocalPdfService.fillPdfForm(
        file: samplePlainPdf,
        fieldValues: {
          'user_full_name': 'Alex Rivera',
          'terms_accepted': true,
        },
        newFields: newFields,
        flatten: false,
        outputTitle: 'Plain_Turned_Interactive',
      );

      final outputFile = File(result.document.storagePath!);
      expect(await outputFile.exists(), isTrue);

      // Step C: Re-inspect the saved PDF - should now have 2 interactive AcroForm fields
      final reInspect = await LocalPdfService.inspectFormFields(outputFile);
      expect(reInspect.totalFields, equals(2));

      final textResult = reInspect.fields.firstWhere((f) => f.name == 'user_full_name');
      expect(textResult.type, equals(PdfFormFieldType.text));
      expect(textResult.value, equals('Alex Rivera'));

      final checkResult = reInspect.fields.firstWhere((f) => f.name == 'terms_accepted');
      expect(checkResult.type, equals(PdfFormFieldType.checkbox));
      expect(checkResult.value, equals(true));
    });

    test('2. Fillable PDF with text fields: detects text & multiline, fills values accurately', () async {
      final inspect = await LocalPdfService.inspectFormFields(sampleTextFormPdf);
      expect(inspect.totalFields, equals(3));

      final commentsField = inspect.fields.firstWhere((f) => f.name == 'comments');
      expect(commentsField.type, equals(PdfFormFieldType.multilineText));

      // Fill with updated values
      final result = await LocalPdfService.fillPdfForm(
        file: sampleTextFormPdf,
        fieldValues: {
          'first_name': 'Elena',
          'last_name': 'Rostova',
          'comments': 'Updated multiline submission statement.',
        },
        flatten: false,
        outputTitle: 'Filled_Text_Form',
      );

      final outputFile = File(result.document.storagePath!);
      expect(await outputFile.exists(), isTrue);

      final reInspect = await LocalPdfService.inspectFormFields(outputFile);
      expect(reInspect.fields.firstWhere((f) => f.name == 'first_name').value, equals('Elena'));
      expect(reInspect.fields.firstWhere((f) => f.name == 'last_name').value, equals('Rostova'));
      expect(reInspect.fields.firstWhere((f) => f.name == 'comments').value, equals('Updated multiline submission statement.'));
    });

    test('3. PDF with checkboxes, dropdowns, and radio buttons: correctly inspects and updates choices', () async {
      final inspect = await LocalPdfService.inspectFormFields(sampleChoiceFormPdf);
      expect(inspect.totalFields, equals(3));

      final countryField = inspect.fields.firstWhere((f) => f.name == 'country');
      expect(countryField.type, equals(PdfFormFieldType.dropdown));
      expect(countryField.options, containsAll(['India', 'United States', 'Germany']));

      final planField = inspect.fields.firstWhere((f) => f.name == 'subscription_plan');
      expect(planField.type, equals(PdfFormFieldType.radio));
      expect(planField.options, containsAll(['Basic', 'Pro', 'Enterprise']));

      // Update choices
      final result = await LocalPdfService.fillPdfForm(
        file: sampleChoiceFormPdf,
        fieldValues: {
          'agree_terms': true,
          'country': 'India',
          'subscription_plan': 'Enterprise',
        },
        flatten: false,
        outputTitle: 'Filled_Choice_Form',
      );

      final outputFile = File(result.document.storagePath!);
      final reInspect = await LocalPdfService.inspectFormFields(outputFile);

      expect(reInspect.fields.firstWhere((f) => f.name == 'agree_terms').value, equals(true));
      expect(reInspect.fields.firstWhere((f) => f.name == 'country').value, equals('India'));
      expect(reInspect.fields.firstWhere((f) => f.name == 'subscription_plan').value, equals('Enterprise'));
    });

    test('4. Multi-page interactive PDF: associates fields with correct page numbers', () async {
      final inspect = await LocalPdfService.inspectFormFields(sampleMultiPageFormPdf);
      expect(inspect.totalFields, equals(3));

      final f1 = inspect.fields.firstWhere((f) => f.name == 'page_1_field');
      expect(f1.pageNumber, equals(1));

      final f2 = inspect.fields.firstWhere((f) => f.name == 'page_2_check');
      expect(f2.pageNumber, equals(2));

      final f3 = inspect.fields.firstWhere((f) => f.name == 'page_3_signature');
      expect(f3.pageNumber, equals(3));
      expect(f3.type, equals(PdfFormFieldType.signature));
    });

    test('5. Saving and reopening completed PDF: preserves all fields and values', () async {
      final filledResult = await LocalPdfService.fillPdfForm(
        file: sampleMultiPageFormPdf,
        fieldValues: {
          'page_1_field': 'Saved & Reopened Value',
          'page_2_check': false,
        },
        flatten: false,
        outputTitle: 'Reopen_Test_Form',
      );

      final savedFile = File(filledResult.document.storagePath!);
      expect(await savedFile.exists(), isTrue);

      final reopenedInspect = await LocalPdfService.inspectFormFields(savedFile);
      expect(reopenedInspect.totalFields, equals(3));
      expect(reopenedInspect.fields.firstWhere((f) => f.name == 'page_1_field').value, equals('Saved & Reopened Value'));
      expect(reopenedInspect.fields.firstWhere((f) => f.name == 'page_2_check').value, equals(false));
    });

    test('6. Flattening test: burns form fields into permanent graphics stream', () async {
      final result = await LocalPdfService.fillPdfForm(
        file: sampleTextFormPdf,
        fieldValues: {
          'first_name': 'Permanent User',
          'last_name': 'Signature Done',
        },
        flatten: true,
        outputTitle: 'Flattened_Output_Test',
      );

      final flattenedFile = File(result.document.storagePath!);
      expect(await flattenedFile.exists(), isTrue);

      // Verify that after flattening, doc.form.fields.count is 0
      final verifyDoc = sf.PdfDocument(inputBytes: await flattenedFile.readAsBytes());
      expect(verifyDoc.pages.count, equals(1));
      expect(verifyDoc.form.fields.count, equals(0));
      verifyDoc.dispose();

      // Also verify through inspectFormFields
      final inspectFlattened = await LocalPdfService.inspectFormFields(flattenedFile);
      expect(inspectFlattened.totalFields, equals(0));
      expect(inspectFlattened.fields, isEmpty);
    });
  });

  group('PDF Forms Screen: Upgraded UI & Form Creation Mode Widget Tests', () {
    testWidgets('7. Initial screen displays hero card with required labels', (tester) async {
      await tester.pumpWidget(createTestApp(const PdfFormsScreen()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('PDF Forms'), findsOneWidget);
      expect(find.text('Select PDF Form to Fill'), findsOneWidget);
    });

    testWidgets('8. Normal PDF displays upgraded empty-state with Fill and Create action buttons', (tester) async {
      await tester.pumpWidget(createTestApp(PdfFormsScreen(
        initialFile: samplePlainPdf,
        initialFileName: 'plain_doc.pdf',
      )));

      await tester.runAsync(() async {
        await Future.delayed(const Duration(milliseconds: 300));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Verifies the two requested actions replace the dead-end notice
      expect(find.text('No Interactive Form Fields Found'), findsOneWidget);
      expect(find.text('Fill Existing Form'), findsOneWidget);
      expect(find.text('Create New Form Fields'), findsOneWidget);
      expect(find.text('Form Designer'), findsOneWidget);
      expect(find.text('Fill Form'), findsOneWidget);
    });

    testWidgets('9. Tapping "Create New Form Fields" switches to Form Designer Mode', (tester) async {
      await tester.pumpWidget(createTestApp(PdfFormsScreen(
        initialFile: samplePlainPdf,
        initialFileName: 'plain_doc.pdf',
      )));

      await tester.runAsync(() async {
        await Future.delayed(const Duration(milliseconds: 300));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Tap Create New Form Fields button
      await tester.tap(find.text('Create New Form Fields'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Verifies designer controls appear
      expect(find.text('Page 1 of 1'), findsOneWidget);
      expect(find.text('Text'), findsOneWidget);
      expect(find.text('Multiline'), findsOneWidget);
      expect(find.text('Checkbox'), findsOneWidget);
      expect(find.text('Dropdown'), findsOneWidget);
      expect(find.text('Date'), findsOneWidget);
      expect(find.text('Signature'), findsOneWidget);
      expect(find.text('Save Form & Fields'), findsOneWidget);
    });

    testWidgets('10. Adding fields in Form Designer mode updates field count and creates inputs', (tester) async {
      await tester.pumpWidget(createTestApp(PdfFormsScreen(
        initialFile: samplePlainPdf,
        initialFileName: 'plain_doc.pdf',
      )));

      await tester.runAsync(() async {
        await Future.delayed(const Duration(milliseconds: 300));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Switch to Form Designer
      await tester.tap(find.text('Create New Form Fields'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Tap to add a Text field
      await tester.tap(find.text('Text'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('text_field_1'), findsWidgets);

      // Switch back to Fill Form mode
      await tester.tap(find.text('Fill Form'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Should now render the Form Fields list with the new field
      expect(find.text('Form Fields to Complete'), findsOneWidget);
      expect(find.text('Save Completed Form'), findsOneWidget);
    });
  });
}
