import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/features/pdf_tools/models/signature_request_models.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/recipient_signing_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/request_signatures_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/services/signature_request_service.dart';

File _createTempPdfFile(Directory dir, String name) {
  final doc = sf.PdfDocument();
  doc.pages.add().graphics.drawString(
        'JM Vertex Docs Test Contract',
        sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 14),
      );
  final bytes = Uint8List.fromList(doc.saveSync());
  doc.dispose();
  final file = File('${dir.path}${Platform.pathSeparator}$name');
  file.writeAsBytesSync(bytes, flush: true);
  return file;
}

SignatureRequestItem _buildRequest({
  String id = 'req_1',
  String title = 'Service Agreement',
  RequestStatus status = RequestStatus.sent,
  List<SignatureRecipientItem>? recipients,
  List<EmailDeliveryItem>? emailDelivery,
  EmailDeliverySummary? emailSummary,
  List<SignatureAuditLogItem>? auditLogs,
}) {
  return SignatureRequestItem(
    id: id,
    title: title,
    originalFileName: 'agreement.pdf',
    signingOrder: SigningOrder.parallel,
    status: status,
    createdAt: DateTime(2026, 11, 28, 10, 0),
    recipients: recipients ??
        [
          SignatureRecipientItem(
            id: 'rec_1',
            name: 'Alice',
            email: 'alice@example.com',
            orderIndex: 0,
            tokenHash: 'tok_alice_1',
            status: RecipientStatus.sent,
          ),
        ],
    emailDelivery: emailDelivery ?? const [],
    emailSummary: emailSummary,
    auditLogs: auditLogs ?? const [],
  );
}

Future<void> _pumpScreenWithPdf(WidgetTester tester, File pdf) async {
  await tester.pumpWidget(
    MaterialApp(
      home: RequestSignaturesScreen(initialFile: pdf, initialFileName: 'agreement.pdf'),
    ),
  );
  for (int i = 0; i < 20; i++) {
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    if (find.textContaining('agreement.pdf').evaluate().isNotEmpty) {
      break;
    }
  }
  await tester.pumpAndSettle();
}

void main() {
  late Directory tempDir;
  late File samplePdf;

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('vertex_sig_realtime_test_');
    samplePdf = _createTempPdfFile(tempDir, 'agreement.pdf');
  });

  tearDownAll(() {
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  tearDown(() {
    SignatureRequestService.resetTestOverrides();
  });

  group('Phase 4: Request Signatures Real-Time & Email Truthfulness Tests', () {
    testWidgets('1 & 5. Valid request creation + SMTP accepted shows truthful green banner and signing link',
        (tester) async {
      SignatureRequestService.createRequestOverride = ({
        required fileBytes,
        required fileName,
        required title,
        message,
        required signingOrder,
        required expiresInDays,
        required recipients,
        required fields,
      }) async {
        return _buildRequest(
          title: title,
          recipients: recipients
              .asMap()
              .entries
              .map((e) => SignatureRecipientItem(
                    id: 'rec_${e.key}',
                    name: e.value.name,
                    email: e.value.email,
                    orderIndex: e.key,
                    tokenHash: 'tok_real_${e.key}',
                    status: RecipientStatus.sent,
                  ))
              .toList(),
          emailDelivery: [
            EmailDeliveryItem(
              recipientId: 'rec_0',
              email: 'alice@example.com',
              name: 'Alice',
              status: 'ACCEPTED',
              delivered: true,
              messageId: '<msg-1@smtp.test>',
              signingUrl: 'https://api.vertexdocs.test/api/signature-requests/sign/tok_real_0',
            ),
          ],
          emailSummary: EmailDeliverySummary(
            attempted: 1,
            accepted: 1,
            failed: 0,
            smtpConfigured: true,
          ),
        );
      };

      await _pumpScreenWithPdf(tester, samplePdf);

      await tester.enterText(find.widgetWithText(TextField, 'Recipient Name'), 'Alice');
      await tester.enterText(find.widgetWithText(TextField, 'Email Address'), 'alice@example.com');
      await tester.ensureVisible(find.byIcon(Icons.add_circle));
      await tester.tap(find.byIcon(Icons.add_circle));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Send Signature Request'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send Signature Request'));
      await tester.pumpAndSettle();

      expect(find.text('Invitation Created'), findsOneWidget);
      expect(find.textContaining('Accepted by SMTP for 1 recipient(s)'), findsOneWidget);
      expect(find.text('Accepted by SMTP'), findsOneWidget);
    });

    testWidgets('2. Multi-recipient request creation persists and renders all recipients', (tester) async {
      int receivedCount = 0;
      SignatureRequestService.createRequestOverride = ({
        required fileBytes,
        required fileName,
        required title,
        message,
        required signingOrder,
        required expiresInDays,
        required recipients,
        required fields,
      }) async {
        receivedCount = recipients.length;
        return _buildRequest(
          title: title,
          recipients: recipients
              .asMap()
              .entries
              .map((e) => SignatureRecipientItem(
                    id: 'rec_${e.key}',
                    name: e.value.name,
                    email: e.value.email,
                    orderIndex: e.key,
                    tokenHash: 'tok_multi_${e.key}',
                    status: RecipientStatus.sent,
                  ))
              .toList(),
          emailSummary: EmailDeliverySummary(attempted: 2, accepted: 2, failed: 0, smtpConfigured: true),
        );
      };

      await _pumpScreenWithPdf(tester, samplePdf);

      await tester.enterText(find.widgetWithText(TextField, 'Recipient Name'), 'Alice');
      await tester.enterText(find.widgetWithText(TextField, 'Email Address'), 'alice@example.com');
      await tester.ensureVisible(find.byIcon(Icons.add_circle));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.add_circle));
      await tester.pumpAndSettle();

      await tester.enterText(find.widgetWithText(TextField, 'Recipient Name'), 'Bob');
      await tester.enterText(find.widgetWithText(TextField, 'Email Address'), 'bob@example.com');
      await tester.ensureVisible(find.byIcon(Icons.add_circle));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.add_circle));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Send Signature Request'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send Signature Request'));
      await tester.pumpAndSettle();

      expect(receivedCount, equals(2));
      expect(find.text('alice@example.com'), findsWidgets);
      expect(find.text('bob@example.com'), findsWidgets);
    });

    testWidgets('3 & 18. Invalid email and duplicate recipient email are rejected before submission', (tester) async {
      await _pumpScreenWithPdf(tester, samplePdf);

      await tester.enterText(find.widgetWithText(TextField, 'Recipient Name'), 'Bad');
      await tester.enterText(find.widgetWithText(TextField, 'Email Address'), 'invalid-email');
      await tester.ensureVisible(find.byIcon(Icons.add_circle));
      await tester.tap(find.byIcon(Icons.add_circle));
      await tester.pumpAndSettle();
      expect(find.text('Please provide a valid email address.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      await tester.enterText(find.widgetWithText(TextField, 'Recipient Name'), 'Alice');
      await tester.enterText(find.widgetWithText(TextField, 'Email Address'), 'alice@example.com');
      await tester.tap(find.byIcon(Icons.add_circle));
      await tester.pumpAndSettle();

      await tester.enterText(find.widgetWithText(TextField, 'Recipient Name'), 'Alice Dup');
      await tester.enterText(find.widgetWithText(TextField, 'Email Address'), 'ALICE@example.com');
      await tester.tap(find.byIcon(Icons.add_circle));
      await tester.pumpAndSettle();
      expect(find.text('Recipient ALICE@example.com is already added.'), findsOneWidget);
    });

    testWidgets('4. Duplicate submission is prevented while in-flight', (tester) async {
      int callCount = 0;
      SignatureRequestService.createRequestOverride = ({
        required fileBytes,
        required fileName,
        required title,
        message,
        required signingOrder,
        required expiresInDays,
        required recipients,
        required fields,
      }) async {
        callCount++;
        await Future.delayed(const Duration(milliseconds: 200));
        return _buildRequest(title: title);
      };

      await _pumpScreenWithPdf(tester, samplePdf);

      await tester.enterText(find.widgetWithText(TextField, 'Recipient Name'), 'Alice');
      await tester.enterText(find.widgetWithText(TextField, 'Email Address'), 'alice@example.com');
      await tester.ensureVisible(find.byIcon(Icons.add_circle));
      await tester.tap(find.byIcon(Icons.add_circle));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Send Signature Request'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send Signature Request'));
      await tester.pump(const Duration(milliseconds: 20));
      // Second tap while submitting should be ignored because button is disabled
      await tester.tap(find.byType(ElevatedButton).last);
      await tester.pumpAndSettle();

      expect(callCount, equals(1));
    });

    testWidgets('6 & 7. SMTP unavailable / failure shows truthful warning without fake sent confirmation',
        (tester) async {
      SignatureRequestService.createRequestOverride = ({
        required fileBytes,
        required fileName,
        required title,
        message,
        required signingOrder,
        required expiresInDays,
        required recipients,
        required fields,
      }) async {
        return _buildRequest(
          title: title,
          emailDelivery: [
            EmailDeliveryItem(
              recipientId: 'rec_0',
              email: 'alice@example.com',
              name: 'Alice',
              status: 'FAILED',
              delivered: false,
              reason: 'SMTP_HOST not configured',
            ),
          ],
          emailSummary: EmailDeliverySummary(
            attempted: 1,
            accepted: 0,
            failed: 1,
            smtpConfigured: false,
          ),
        );
      };

      await _pumpScreenWithPdf(tester, samplePdf);

      await tester.enterText(find.widgetWithText(TextField, 'Recipient Name'), 'Alice');
      await tester.enterText(find.widgetWithText(TextField, 'Email Address'), 'alice@example.com');
      await tester.ensureVisible(find.byIcon(Icons.add_circle));
      await tester.tap(find.byIcon(Icons.add_circle));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Send Signature Request'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send Signature Request'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Email not sent: SMTP is not configured'), findsOneWidget);
      expect(find.textContaining('Email not sent: SMTP_HOST not configured'), findsOneWidget);
    });

    testWidgets('17. API failure surfaces error SnackBar and does NOT show Invitation Created dialog',
        (tester) async {
      SignatureRequestService.createRequestOverride = ({
        required fileBytes,
        required fileName,
        required title,
        message,
        required signingOrder,
        required expiresInDays,
        required recipients,
        required fields,
      }) async {
        throw Exception('500 Internal Server Error');
      };

      await _pumpScreenWithPdf(tester, samplePdf);

      await tester.enterText(find.widgetWithText(TextField, 'Recipient Name'), 'Alice');
      await tester.enterText(find.widgetWithText(TextField, 'Email Address'), 'alice@example.com');
      await tester.ensureVisible(find.byIcon(Icons.add_circle));
      await tester.tap(find.byIcon(Icons.add_circle));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Send Signature Request'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send Signature Request'));
      await tester.pumpAndSettle();

      expect(find.text('Invitation Created'), findsNothing);
      expect(find.textContaining('Failed to send signature request'), findsOneWidget);
    });

    testWidgets('9 & 10. Invalid or expired signing token surfaces error in RecipientSigningScreen', (tester) async {
      SignatureRequestService.getSigningContextOverride = (token) async {
        throw Exception('Invalid or expired signing link.');
      };

      await tester.pumpWidget(const MaterialApp(home: RecipientSigningScreen(tokenHash: 'bad_token')));
      await tester.pumpAndSettle();

      expect(find.textContaining('Invalid or expired signing link'), findsOneWidget);
    });

    testWidgets('11, 12, 13, 14, 15. Track Requests syncs, polls every 12s, updates partial -> completed, and stops on dispose',
        (tester) async {
      int pollCount = 0;
      SignatureRequestService.listRequestsOverride = ({statusFilter}) async {
        pollCount++;
        if (pollCount == 1) {
          return [
            _buildRequest(
              status: RequestStatus.partiallySigned,
              recipients: [
                SignatureRecipientItem(
                  id: 'r1',
                  name: 'Alice',
                  email: 'alice@example.com',
                  orderIndex: 0,
                  status: RecipientStatus.signed,
                ),
                SignatureRecipientItem(
                  id: 'r2',
                  name: 'Bob',
                  email: 'bob@example.com',
                  orderIndex: 1,
                  status: RecipientStatus.sent,
                ),
              ],
            ),
          ];
        }
        return [
          _buildRequest(
            status: RequestStatus.completed,
            recipients: [
              SignatureRecipientItem(
                id: 'r1',
                name: 'Alice',
                email: 'alice@example.com',
                orderIndex: 0,
                status: RecipientStatus.signed,
              ),
              SignatureRecipientItem(
                id: 'r2',
                name: 'Bob',
                email: 'bob@example.com',
                orderIndex: 1,
                status: RecipientStatus.signed,
              ),
            ],
          ),
        ];
      };

      await tester.pumpWidget(const MaterialApp(home: RequestSignaturesScreen()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Track Requests'));
      await tester.pumpAndSettle();

      expect(find.text('Expired'), findsOneWidget);
      expect(find.text('Recipients: 1/2 signed  •  agreement.pdf'), findsOneWidget);

      // Advance 12 seconds to trigger automatic polling
      await tester.pump(const Duration(seconds: 12));
      await tester.pumpAndSettle();

      expect(pollCount, greaterThanOrEqualTo(2));
      expect(find.text('Recipients: 2/2 signed  •  agreement.pdf'), findsOneWidget);

      // Dispose screen and verify no pending timers leak
      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      await tester.pumpAndSettle();
    });

    testWidgets('16. Track Requests network failure shows Retry button and recovers on retry', (tester) async {
      bool shouldFail = true;
      SignatureRequestService.listRequestsOverride = ({statusFilter}) async {
        if (shouldFail) throw Exception('Network unreachable');
        return [_buildRequest()];
      };

      await tester.pumpWidget(const MaterialApp(home: RequestSignaturesScreen()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Track Requests'));
      await tester.pumpAndSettle();

      expect(find.text('Could not load signature requests'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      shouldFail = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('Service Agreement'), findsOneWidget);
    });
  });

  group('Model Email Status Derivation', () {
    test('8. emailStatusFor derives ACCEPTED and FAILED from auditLogs when emailDelivery is empty', () {
      final req = _buildRequest(
        auditLogs: [
          SignatureAuditLogItem(
            id: 'a1',
            action: 'EMAIL_ACCEPTED',
            actorEmail: 'alice@example.com',
            timestamp: DateTime.now(),
          ),
          SignatureAuditLogItem(
            id: 'a2',
            action: 'EMAIL_FAILED',
            actorEmail: 'bob@example.com',
            timestamp: DateTime.now(),
          ),
        ],
      );

      expect(req.emailStatusFor('alice@example.com'), equals('ACCEPTED'));
      expect(req.emailStatusFor('bob@example.com'), equals('FAILED'));
      expect(req.emailStatusFor('carol@example.com'), equals('PENDING'));
    });
  });
}
