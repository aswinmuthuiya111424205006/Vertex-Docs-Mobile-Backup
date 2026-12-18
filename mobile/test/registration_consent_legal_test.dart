import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:vertexdoxs/core/constants/legal_config.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/auth/screens/register_screen.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/legal/screens/privacy_policy_screen.dart';
import 'package:vertexdoxs/features/legal/screens/terms_of_service_screen.dart';

void main() {
  group(
    'Phase 2 Stage 1 - Registration Privacy Foundation & Legal Screens',
    () {
      test('LegalConfig safety switch is enabled for approved production legal documents', () {
        expect(LegalConfig.LEGAL_DOCUMENTS_APPROVED, isTrue);
        expect(LegalConfig.termsVersion, equals('1.0.0'));
        expect(LegalConfig.privacyPolicyVersion, equals('1.0.0'));
        expect(
          LegalConfig.draftBannerText,
          equals('DRAFT FOR AUDIT REVIEW - NOT A PRODUCTION CONTRACT'),
        );
        expect(
          LegalConfig.registrationDraftNotice,
          contains('Pre-Release Evaluation: Final production legal documents'),
        );
      });

      testWidgets(
        'TermsOfServiceScreen displays approved version without draft banner',
        (WidgetTester tester) async {
          await tester.pumpWidget(
            const MaterialApp(home: TermsOfServiceScreen()),
          );

          // Verify draft banner is hidden once approved
          expect(
            find.text('DRAFT FOR AUDIT REVIEW - NOT A PRODUCTION CONTRACT'),
            findsNothing,
          );
          expect(
            find.text('Version ${LegalConfig.termsVersion}'),
            findsOneWidget,
          );

          // Verify structured clauses
          expect(find.text('1. Acceptance of Terms'), findsOneWidget);
          expect(find.text('2. Description of Service'), findsOneWidget);
          expect(find.text('5. Cloud AI Processing Consent'), findsOneWidget);
          expect(
            find.text('6. Intellectual Property & Document Ownership'),
            findsOneWidget,
          );
        },
      );

      testWidgets(
        'PrivacyPolicyScreen displays approved version without draft banner',
        (WidgetTester tester) async {
          await tester.pumpWidget(
            const MaterialApp(home: PrivacyPolicyScreen()),
          );

          // Verify draft banner is hidden once approved
          expect(
            find.text('DRAFT FOR AUDIT REVIEW - NOT A PRODUCTION CONTRACT'),
            findsNothing,
          );
          expect(
            find.text('Version ${LegalConfig.privacyPolicyVersion}'),
            findsOneWidget,
          );

          // Verify privacy notice sections
          expect(
            find.text('1. Overview & Data Protection Principles'),
            findsOneWidget,
          );
          expect(find.text('2. Information We Collect'), findsOneWidget);
          expect(
            find.text('3. Third-Party Data Disclosures & Cloud AI'),
            findsOneWidget,
          );
          expect(
            find.text('5. Data Retention & Account Deletion'),
            findsOneWidget,
          );
        },
      );

      testWidgets(
        'RegisterScreen displays separate consent checkboxes & enforces mandatory selections',
        (WidgetTester tester) async {
          await tester.pumpWidget(
            MultiProvider(
              providers: [
                ChangeNotifierProvider(create: (_) => AuthProvider()),
                ChangeNotifierProvider(create: (_) => DocumentProvider()),
              ],
              child: MaterialApp(
                routes: {
                  '/': (context) => const RegisterScreen(),
                  '/legal/terms': (context) => const TermsOfServiceScreen(),
                  '/legal/privacy': (context) => const PrivacyPolicyScreen(),
                },
              ),
            ),
          );

          // Draft evaluation warning banner is hidden once legal documents are approved
          expect(find.text(LegalConfig.registrationDraftNotice), findsNothing);

          // Verify mandatory checkboxes exist
          final termsCheckbox = find.byKey(
            const Key('register_terms_checkbox'),
          );
          final privacyCheckbox = find.byKey(
            const Key('register_privacy_checkbox'),
          );
          final cloudAiCheckbox = find.byKey(
            const Key('register_cloud_ai_checkbox'),
          );
          final marketingCheckbox = find.byKey(
            const Key('register_marketing_checkbox'),
          );

          expect(termsCheckbox, findsOneWidget);
          expect(privacyCheckbox, findsOneWidget);
          expect(cloudAiCheckbox, findsOneWidget);
          expect(marketingCheckbox, findsOneWidget);

          // Initially, checkboxes are unchecked
          expect(tester.widget<Checkbox>(termsCheckbox).value, isFalse);
          expect(tester.widget<Checkbox>(privacyCheckbox).value, isFalse);
          expect(tester.widget<Checkbox>(cloudAiCheckbox).value, isFalse);
          expect(tester.widget<Checkbox>(marketingCheckbox).value, isFalse);

          // Fill in text fields (4 fields: Full Name, Email, Password, Confirm Password)
          final textFields = find.byType(TextFormField);
          expect(textFields, findsNWidgets(4));

          await tester.enterText(textFields.at(0), 'Test User');
          await tester.enterText(textFields.at(1), 'test@example.com');
          await tester.enterText(textFields.at(2), 'password123');
          await tester.enterText(textFields.at(3), 'password123');
          await tester.pump();

          // Tap Create Account without consenting
          final submitButton = find.text('Create Account');
          await tester.ensureVisible(submitButton);
          await tester.tap(submitButton);
          await tester.pumpAndSettle();

          // Validation error message appears
          expect(
            find.text(
              'Accepting Terms and acknowledging the Privacy Notice is required to register.',
            ),
            findsOneWidget,
          );

          // Now check Terms
          await tester.ensureVisible(termsCheckbox);
          await tester.tap(termsCheckbox);
          await tester.pumpAndSettle();
          expect(tester.widget<Checkbox>(termsCheckbox).value, isTrue);

          // Still error because Privacy Notice is not checked
          await tester.ensureVisible(submitButton);
          await tester.tap(submitButton);
          await tester.pumpAndSettle();
          expect(
            find.text(
              'Accepting Terms and acknowledging the Privacy Notice is required to register.',
            ),
            findsOneWidget,
          );

          // Check Privacy Notice
          await tester.ensureVisible(privacyCheckbox);
          await tester.tap(privacyCheckbox);
          await tester.pumpAndSettle();
          expect(tester.widget<Checkbox>(privacyCheckbox).value, isTrue);

          // Check optional Cloud AI
          await tester.ensureVisible(cloudAiCheckbox);
          await tester.tap(cloudAiCheckbox);
          await tester.pumpAndSettle();
          expect(tester.widget<Checkbox>(cloudAiCheckbox).value, isTrue);

          // Validation error disappears
          expect(
            find.text(
              'Accepting Terms and acknowledging the Privacy Notice is required to register.',
            ),
            findsNothing,
          );
        },
      );
    },
  );
}
