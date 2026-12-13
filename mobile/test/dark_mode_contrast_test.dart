import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:vertexdoxs/core/constants/app_colors.dart';
import 'package:vertexdoxs/core/localization/app_localizations.dart';
import 'package:vertexdoxs/core/theme/app_theme.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/dashboard/widgets/storage_summary_card.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/pdf_intelligence/screens/ai_question_generator_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/pdf_tools_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/widgets/output_filename_field.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Light Mode Only Contrast & Theme Enforcement Tests', () {
    testWidgets('Phase 1 & 7: AppColors always resolves to Light Mode even under arbitrary ThemeData', (tester) async {
      await tester.pumpWidget(
        Theme(
          data: AppTheme.lightTheme,
          child: Builder(
            builder: (context) {
              expect(AppColors.isDarkMode(context), isFalse);
              expect(AppColors.backgroundColor(context), equals(AppColors.background));
              expect(AppColors.textColor(context), equals(AppColors.text));
              expect(AppColors.surfaceCardColor(context), equals(AppColors.surface));
              expect(AppColors.inputFillColor(context), equals(AppColors.surfaceMuted));
              return const SizedBox();
            },
          ),
        ),
      );

      await tester.pumpWidget(
        Theme(
          data: ThemeData.dark(),
          child: Builder(
            builder: (context) {
              expect(AppColors.isDarkMode(context), isFalse);
              expect(AppColors.backgroundColor(context), equals(AppColors.background));
              expect(AppColors.textColor(context), equals(AppColors.text));
              expect(AppColors.surfaceCardColor(context), equals(AppColors.surface));
              expect(AppColors.elevatedSurfaceColor(context), equals(AppColors.surfaceMuted));
              expect(AppColors.inputFillColor(context), equals(AppColors.surfaceMuted));
              expect(AppColors.borderColor(context), equals(AppColors.border));
              return const SizedBox();
            },
          ),
        ),
      );
    });

    testWidgets('Phase 2: Home StorageSummaryCard renders cleanly in Light Mode', (tester) async {
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => AuthProvider()),
            ChangeNotifierProvider(create: (_) => DocumentProvider()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            themeMode: ThemeMode.light,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(
              body: SingleChildScrollView(
                child: StorageSummaryCard(),
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.text('₹49/mo'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsAtLeastNWidgets(1));
    });

    testWidgets('Phase 3: PdfToolsScreen uses light background and clean tool filters', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const PdfToolsScreen(),
        ),
      );

      await tester.pumpAndSettle();

      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(scaffold.backgroundColor, equals(AppColors.background));

      expect(find.text('33 PDF Tools & AI Engine'), findsNothing);
      expect(find.textContaining('All ('), findsOneWidget);
      expect(find.textContaining('Favorites ('), findsOneWidget);
    });

    testWidgets('Phase 4: AiQuestionGeneratorScreen renders light mode UI cleanly with visible headings', (tester) async {
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => DocumentProvider()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const AiQuestionGeneratorScreen(),
          ),
        ),
      );

      await tester.pumpAndSettle();

      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(scaffold.backgroundColor, equals(AppColors.background));

      expect(find.text('Select PDF Document'), findsAtLeastNWidgets(1));
      expect(find.text('Generator Settings'), findsOneWidget);
      expect(find.text('Easy'), findsOneWidget);
      expect(find.text('Medium'), findsOneWidget);
      expect(find.text('Hard'), findsOneWidget);
      expect(find.text('Generate Grounded Questions'), findsOneWidget);
    });

    testWidgets('Phase 5: OutputFilenameField renders with light theme styling', (tester) async {
      final controller = TextEditingController(text: 'test_document');

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: OutputFilenameField(
              controller: controller,
              label: 'Output File Name',
              hintText: 'Enter name',
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Output File Name'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('.pdf'), findsOneWidget);

      final textField = tester.widget<TextField>(find.byType(TextField));
      expect(textField.style?.color, equals(AppColors.text));
    });
  });
}
