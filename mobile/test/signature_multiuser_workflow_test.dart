import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/features/pdf_tools/models/signature_request_models.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/recipient_signing_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/request_signatures_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/services/signature_request_service.dart';
import 'package:vertexdoxs/features/pdf_tools/utils/signature_trimmer.dart';

File _createPdf(Directory dir, String name) {
  final doc = sf.PdfDocument();
  doc.pages.add().graphics.drawString(
        'Multi-User E-Sign Contract',
        sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 14),
      );
  final bytes = Uint8List.fromList(doc.saveSync());
  doc.dispose();
  final file = File('${dir.path}${Platform.pathSeparator}$name');
  file.writeAsBytesSync(bytes, flush: true);
  return file;
}

void main() {
  late Directory tempDir;
  late File samplePdf;

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('vertex_multi_sig_test_');
    samplePdf = _createPdf(tempDir, 'contract.pdf');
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

  group('Multi-User Signature Models & PNG Trimmer', () {
    test('Recipient and Request model parse phoneNumber, OTP flags, events & direction', () {
      final req = SignatureRequestItem.fromJson({
        'id': 'req_99',
        'senderName': 'Aswin',
        'senderEmail': 'aswin@example.com',
        'title': 'Employment Contract',
        'originalFileName': 'contract.pdf',
        'signingOrder': 'SEQUENTIAL',
        'status': 'VIEWED',
        'direction': 'RECEIVED',
        'allowGuestSigning': false,
        'requireOtpVerification': true,
        'originalSha256': 'abc123',
        'documentVersion': 2,
        'createdAt': '2026-12-10T10:00:00.000Z',
        'myRecipient': {
          'id': 'rec_2',
          'name': 'Bob',
          'email': 'bob@example.com',
          'phoneNumber': '+919876500000',
          'signingToken': 'tok_bob_secret',
          'status': 'VIEWED',
        },
        'recipients': [
          {
            'id': 'rec_1',
            'name': 'Alice',
            'email': 'alice@example.com',
            'orderIndex': 0,
            'status': 'SIGNED',
          },
          {
            'id': 'rec_2',
            'name': 'Bob',
            'email': 'bob@example.com',
            'phoneNumber': '+919876500000',
            'orderIndex': 1,
            'signingToken': 'tok_bob_secret',
            'status': 'VIEWED',
          },
        ],
        'events': [
          {
            'id': 'ev_1',
            'eventType': 'CREATED',
            'actorEmail': 'aswin@example.com',
            'message': 'Request created',
            'createdAt': '2026-12-10T10:00:00.000Z',
          }
        ],
      });

      expect(req.direction, equals('RECEIVED'));
      expect(req.allowGuestSigning, isFalse);
      expect(req.requireOtpVerification, isTrue);
      expect(req.documentVersion, equals(2));
      expect(req.myRecipient?.effectiveToken, equals('tok_bob_secret'));
      expect(req.myRecipient?.phoneNumber, equals('+919876500000'));
      expect(req.events.length, equals(1));
    });

    testWidgets('SignatureTrimmer renders non-empty typed PNG bytes', (tester) async {
      Uint8List? bytes;
      await tester.runAsync(() async {
        bytes = await SignatureTrimmer.renderTypedSignaturePng(
          typedText: 'Alice Partner',
          inkColor: const Color(0xFF0F172A),
        );
      });
      expect(bytes, isNotNull);
      expect(bytes!.length, greaterThan(150));
      // PNG magic header: 89 50 4E 47
      expect(bytes!.sublist(0, 4), equals([0x89, 0x50, 0x4E, 0x47]));
    });
  });

  group('Requester Multi-Signer & Dashboard Flow', () {
    testWidgets('Can add recipient with phone number and switch to Received Requests', (tester) async {
      SignatureRequestService.listRequestsOverride = ({statusFilter}) async {
        return [
          SignatureRequestItem(
            id: 'req_recv_1',
            senderName: 'Owner',
            senderEmail: 'owner@example.com',
            title: 'Vendor NDA',
            originalFileName: 'vendor_nda.pdf',
            direction: 'RECEIVED',
            status: RequestStatus.sent,
            createdAt: DateTime(2026, 12, 11),
            myRecipient: SignatureRecipientItem(
              id: 'r_me',
              name: 'Signer Bob',
              email: 'bob@example.com',
              signingToken: 'tok_bob_1',
              status: RecipientStatus.sent,
            ),
            recipients: [
              SignatureRecipientItem(
                id: 'r_me',
                name: 'Signer Bob',
                email: 'bob@example.com',
                status: RecipientStatus.sent,
              ),
            ],
          ),
        ];
      };

      await tester.pumpWidget(
        MaterialApp(
          home: RequestSignaturesScreen(
            initialFile: samplePdf,
            initialFileName: 'contract.pdf',
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.widgetWithText(TextField, 'Recipient Name'), 'Bob Signer');
      await tester.enterText(find.widgetWithText(TextField, 'Email Address'), 'bob@example.com');
      await tester.enterText(find.widgetWithText(TextField, 'Phone Number (Optional)'), '+919999900000');
      await tester.ensureVisible(find.byIcon(Icons.add_circle));
      await tester.tap(find.byIcon(Icons.add_circle));
      await tester.pumpAndSettle();

      expect(find.textContaining('+919999900000'), findsOneWidget);
      expect(find.textContaining('Allow Guest Signing'), findsOneWidget);
      expect(find.textContaining('Require Email OTP Verification'), findsOneWidget);

      await tester.tap(find.text('Track Requests'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Received Requests'));
      await tester.pumpAndSettle();

      expect(find.text('Vendor NDA'), findsOneWidget);
      expect(find.text('Review & Sign'), findsOneWidget);
    });
  });

  group('Recipient Signing Screen OTP & Consent Workflow', () {
    testWidgets('OTP gate unlocks after verifyOtp, requires consent checkbox, and submits real PNG signature',
        (tester) async {
      bool otpUnlocked = false;
      String? capturedSig;

      SignatureRequestService.getSigningContextOverride = (tok) async {
        return RecipientSigningContext(
          requestId: 'req_otp_1',
          title: 'Protected Consulting Contract',
          originalFileName: 'consulting.pdf',
          status: RequestStatus.sent,
          signingOrder: SigningOrder.sequential,
          requireOtpVerification: true,
          otpVerified: otpUnlocked,
          recipient: SignatureRecipientItem(
            id: 'rec_alice',
            name: 'Alice Partner',
            email: 'alice@example.com',
            status: RecipientStatus.sent,
          ),
          fields: [
            SignatureFieldItem(
              id: 'f_sig',
              recipientId: 'rec_alice',
              fieldType: SignatureFieldType.signature,
              pageIndex: 0,
              normalizedX: 0.1,
              normalizedY: 0.7,
              normalizedWidth: 0.3,
              normalizedHeight: 0.1,
            ),
          ],
          allRecipients: [
            SignatureRecipientItem(
              id: 'rec_alice',
              name: 'Alice Partner',
              email: 'alice@example.com',
              status: RecipientStatus.sent,
            ),
          ],
        );
      };

      SignatureRequestService.requestOtpOverride = (tok) async {
        return {'sent': true, 'maskedEmail': 'al***@example.com'};
      };
      SignatureRequestService.verifyOtpOverride = (tok, code) async {
        if (code == '654321') {
          otpUnlocked = true;
          return true;
        }
        throw Exception('Invalid OTP');
      };
      SignatureRequestService.submitSignatureOverride = ({
        required tokenHash,
        required fieldValues,
        signatureData,
      }) async {
        capturedSig = signatureData;
        return true;
      };

      await tester.pumpWidget(
        const MaterialApp(
          home: RecipientSigningScreen(tokenHash: 'tok_otp_alice'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Identity Verification Required (OTP)'), findsOneWidget);

      await tester.tap(find.text('Send Verification Code'));
      await tester.pumpAndSettle();
      expect(find.textContaining('al***@example.com'), findsOneWidget);

      await tester.enterText(
          find.widgetWithText(TextField, '6-Digit Verification Code'), '654321');
      await tester.tap(find.text('Verify & Unlock Document'));
      await tester.pumpAndSettle();

      expect(find.text('Assigned Fields'), findsOneWidget);

      // Switch to Typed signature mode so we don't depend on drag canvas offsets
      await tester.tap(find.text('Type'));
      await tester.pumpAndSettle();

      // Submitting without consent checkbox shows snackbar & blocks submit
      await tester.ensureVisible(find.text('Sign & Complete Document'));
      await tester.tap(find.text('Sign & Complete Document'));
      await tester.pump();
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
      await tester.pumpAndSettle();
      expect(capturedSig, isNull);
      expect(find.textContaining('Please accept electronic signing consent'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      // Accept consent and submit real typed PNG signature
      await tester.ensureVisible(find.text('Electronic Signing Consent'));
      await tester.tap(find.text('Electronic Signing Consent'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Sign & Complete Document'));
      await tester.tap(find.text('Sign & Complete Document'));
      await tester.pump();
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
      await tester.pumpAndSettle();

      expect(capturedSig, isNotNull);
      expect(capturedSig!.startsWith('data:image/png;base64,'), isTrue);
      // Real PNG must be substantially larger than old 1x1 stub
      expect(capturedSig!.length, greaterThan(200));
      expect(find.text('Document Signed'), findsOneWidget);
    });
  });
}
