import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vertexdoxs/core/constants/app_colors.dart';
import 'package:vertexdoxs/core/theme/app_theme.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/pdf_tools_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
    'PdfToolsScreen displays all 7 category headings in light and dark themes without altering tools',
    (tester) async {
      tester.view.physicalSize = const Size(540, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      for (final isDark in [false, true]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
            home: PdfToolsScreen(key: ValueKey(isDark)),
          ),
        );
        await tester.pumpAndSettle();

        // First heading visible at top
        expect(find.text('ORGANIZE PDF'), findsWidgets);
        final organizeText = tester.widget<Text>(
          find.text('ORGANIZE PDF').first,
        );
        expect(
          organizeText.style?.color,
          isDark ? AppColors.darkTextSecondary : AppColors.textSecondary,
        );

        // Scroll through the ListView and verify remaining category headings appear
        const expectedHeadings = [
          'OPTIMIZE PDF',
          'CONVERT TO PDF',
          'CONVERT FROM PDF',
          'EDIT PDF',
          'PDF SECURITY',
          'PDF INTELLIGENCE',
        ];
        for (final heading in expectedHeadings) {
          await tester.scrollUntilVisible(
            find.text(heading).first,
            400,
            scrollable: find.byType(Scrollable).first,
          );
          expect(find.text(heading), findsWidgets);
        }

        // Verify search filtering preserves category heading matching
        await tester.scrollUntilVisible(
          find.byType(TextField).first,
          -400,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.enterText(find.byType(TextField).first, 'JPG to PDF');
        await tester.pumpAndSettle();
        expect(find.text('CONVERT TO PDF'), findsOneWidget);
        expect(find.text('ORGANIZE PDF'), findsNothing);
      }
    },
  );
}
