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

  group('Dark Mode Contrast & Theme Refinement Tests', () {
    testWidgets('Phase 1: Dark theme tokens match official green design system', (tester) async {
      expect(AppColors.darkBackground, equals(const Color(0xFF071B14)));
      expect(AppColors.darkSurfaceCard, equals(const Color(0xFF0D281D)));
      expect(AppColors.darkElevatedSurface, equals(const Color(0xFF123A29)));
      expect(AppColors.darkPrimary, equals(const Color(0xFF00B85A)));
      expect(AppColors.darkTextPrimary, equals(const Color(0xFFFFFFFF)));
      expect(AppColors.darkTextSecondary, equals(const Color(0xFFB8C9BF)));
      expect(AppColors.darkTextMuted, equals(const Color(0xFF82998B)));
      expect(AppColors.darkBorder, equals(const Color(0xFF28523D)));
    });

    testWidgets('Phase 1 & 7: AppColors helpers adapt dynamically between light and dark modes', (tester) async {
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
          data: AppTheme.darkTheme,
          child: Builder(
            builder: (context) {
              expect(AppColors.isDarkMode(context), isTrue);
              expect(AppColors.backgroundColor(context), equals(const Color(0xFF071B14)));
              expect(AppColors.textColor(context), equals(const Color(0xFFFFFFFF)));
              expect(AppColors.surfaceCardColor(context), equals(const Color(0xFF0D281D)));
              expect(AppColors.elevatedSurfaceColor(context), equals(const Color(0xFF123A29)));
              expect(AppColors.inputFillColor(context), equals(const Color(0xFF123A29)));
              expect(AppColors.borderColor(context), equals(const Color(0xFF28523D)));
              return const SizedBox();
            },
          ),
        ),
      );
    });

    testWidgets('Phase 2: Home StorageSummaryCard renders green Cloud Vault promo card in dark mode', (tester) async {
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => AuthProvider()),
            ChangeNotifierProvider(create: (_) => DocumentProvider()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: ThemeMode.dark,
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

    testWidgets('Phase 3: PdfToolsScreen uses dark background and removes promotional banner', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: const PdfToolsScreen(),
        ),
      );

      await tester.pumpAndSettle();

      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(scaffold.backgroundColor, equals(const Color(0xFF071B14)));

      // Ensure promotional banner is removed
      expect(find.text('33 PDF Tools & AI Engine'), findsNothing);
      expect(find.textContaining('Search 33 tools'), findsNothing);

      // Verify dynamic tool search bar and category chips are present
      expect(find.textContaining('All ('), findsOneWidget);
      expect(find.textContaining('Favorites ('), findsOneWidget);
    });

    testWidgets('Phase 4: AiQuestionGeneratorScreen renders dark mode UI cleanly with visible headings', (tester) async {
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => DocumentProvider()),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const AiQuestionGeneratorScreen(),
          ),
        ),
      );

      await tester.pumpAndSettle();

      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(scaffold.backgroundColor, equals(const Color(0xFF071B14)));

      expect(find.text('Select PDF Document'), findsAtLeastNWidgets(1));
      expect(find.text('Generator Settings'), findsOneWidget);
      expect(find.text('Easy'), findsOneWidget);
      expect(find.text('Medium'), findsOneWidget);
      expect(find.text('Hard'), findsOneWidget);
      expect(find.text('Generate Grounded Questions'), findsOneWidget);
    });

    testWidgets('Phase 5: OutputFilenameField renders with proper dark theme styling', (tester) async {
      final controller = TextEditingController(text: 'test_document');

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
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
      expect(textField.style?.color, equals(AppColors.darkTextPrimary));
    });
  });
}
