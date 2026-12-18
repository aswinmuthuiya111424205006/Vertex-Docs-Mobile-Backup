import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import 'package:vertexdoxs/core/constants/app_constants.dart';
import 'package:vertexdoxs/core/network/api_client.dart';

import 'package:vertexdoxs/features/pdf_tools/models/pdf_tool_registry.dart';
import 'package:vertexdoxs/features/pdf_tools/models/signature_request_models.dart';
import 'package:vertexdoxs/features/pdf_tools/services/signature_request_service.dart';
import 'package:vertexdoxs/features/pdf_intelligence/models/ai_question_model.dart';
import 'package:vertexdoxs/features/pdf_intelligence/services/ai_question_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Helper to create a test multi-page PDF with realistic text content.
  Uint8List createTestPdfWithContent() {
    final doc = sf.PdfDocument();

    // Page 1
    final page1 = doc.pages.add();
    final fontTitle = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 14, style: sf.PdfFontStyle.bold);
    final fontBody = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 11);

    page1.graphics.drawString(
      'Vertex System Architecture Specification',
      fontTitle,
      bounds: Rect.fromLTWH(20, 20, 500, 24),
    );
    page1.graphics.drawString(
      'The Vertex Vault Engine is defined as a cryptographically authenticated decentralized storage gateway. '
      'It enforces AES-256 GCM encryption on all incoming file payloads before writing to local disk blocks. '
      'All user access tokens expire strictly after fifteen minutes of total inactivity.',
      fontBody,
      bounds: Rect.fromLTWH(20, 50, 500, 100),
    );

    // Page 2
    final page2 = doc.pages.add();
    page2.graphics.drawString(
      'Distributed Consensus Protocol',
      fontTitle,
      bounds: Rect.fromLTWH(20, 20, 500, 24),
    );
    page2.graphics.drawString(
      'A quorum requires a minimum threshold of sixty-six percent of active cluster nodes. '
      'The heartbeat timer interval is calibrated to two hundred milliseconds across all nodes. '
      'Network partitions trigger automatic failover procedures within three seconds.',
      fontBody,
      bounds: Rect.fromLTWH(20, 50, 500, 100),
    );

    final bytes = doc.saveSync();
    doc.dispose();
    return Uint8List.fromList(bytes);
  }

  group('Phase H: Tool Registry Verification (Tools 71 & 72)', () {
    test('Tool 71: Request Signatures is registered and properly configured', () {
      final tool = PdfToolRegistry.getById('request-signatures');
      expect(tool, isNotNull);
      expect(tool!.name, equals('Request Signatures'));
      expect(tool.category, equals(PdfToolCategory.security));
      expect(tool.availabilityStatus, equals(ToolAvailability.available));
      expect(tool.route, equals('/pdf-tools/request-signatures'));
      expect(tool.badgeText, equals('AUDIT TRAIL VERIFIED'));
    });

    test('Tool 72: AI Question Generator is registered and properly configured', () {
      final tool = PdfToolRegistry.getById('ai-question-generator');
      expect(tool, isNotNull);
      expect(tool!.name, equals('AI Question Generator'));
      expect(tool.category, equals(PdfToolCategory.intelligence));
      expect(tool.availabilityStatus, equals(ToolAvailability.available));
      expect(tool.route, equals('/pdf-tools/ai-question-generator'));
      expect(tool.badgeText, equals('AI GROUNDED'));
    });

    test('Total tool registry count reflects complete tool definitions', () {
      expect(PdfToolRegistry.tools.length, equals(70));
    });
  });

  group('Tool 71: Request Signatures Model & Workflow Tests', () {
    test('Enum serialization and values', () {
      expect(SigningOrder.parallel.apiValue, equals('PARALLEL'));
      expect(SigningOrder.sequential.apiValue, equals('SEQUENTIAL'));
      expect(SigningOrder.fromString('SEQUENTIAL'), equals(SigningOrder.sequential));

      expect(RequestStatus.sent.displayName, equals('Sent'));
      expect(RequestStatus.completed.displayName, equals('Completed'));
      expect(RequestStatus.fromString('PARTIALLY_SIGNED'), equals(RequestStatus.partiallySigned));

      expect(SignatureFieldType.signature.apiValue, equals('SIGNATURE'));
      expect(SignatureFieldType.date.displayName, equals('Date'));
      expect(SignatureFieldType.fromString('INITIALS'), equals(SignatureFieldType.initials));
    });

    test('SignatureRequestItem and Recipient JSON serialization', () {
      final now = DateTime.now();
      final item = SignatureRequestItem(
        id: 'req_123',
        title: 'Master Service Agreement',
        message: 'Please review and execute.',
        originalFileName: 'msa.pdf',
        signingOrder: SigningOrder.sequential,
        status: RequestStatus.sent,
        createdAt: now,
        recipients: [
          SignatureRecipientItem(
            id: 'rec_1',
            name: 'Alice Johnson',
            email: 'alice@example.com',
            orderIndex: 0,
            tokenHash: 'token_abc123',
            status: RecipientStatus.sent,
          ),
          SignatureRecipientItem(
            id: 'rec_2',
            name: 'Bob Smith',
            email: 'bob@example.com',
            orderIndex: 1,
            tokenHash: 'token_def456',
            status: RecipientStatus.pending,
          ),
        ],
        fields: [
          SignatureFieldItem(
            id: 'field_1',
            recipientId: 'rec_1',
            fieldType: SignatureFieldType.signature,
            pageIndex: 0,
            normalizedX: 0.1,
            normalizedY: 0.8,
            normalizedWidth: 0.3,
            normalizedHeight: 0.08,
          ),
        ],
        auditLogs: [
          SignatureAuditLogItem(
            id: 'log_1',
            action: 'CREATED',
            actorEmail: 'sender@example.com',
            timestamp: now,
          ),
        ],
      );

      final jsonMap = {
        'id': item.id,
        'title': item.title,
        'message': item.message,
        'originalFileName': item.originalFileName,
        'signingOrder': item.signingOrder.apiValue,
        'status': item.status.apiValue,
        'createdAt': item.createdAt.toIso8601String(),
        'recipients': item.recipients.map((r) => r.toJson()).toList(),
        'fields': item.fields.map((f) => f.toJson()).toList(),
        'auditLogs': [
          {
            'id': 'log_1',
            'action': 'CREATED',
            'actorEmail': 'sender@example.com',
            'timestamp': now.toIso8601String(),
          }
        ],
      };

      final deserialized = SignatureRequestItem.fromJson(jsonMap);
      expect(deserialized.id, equals('req_123'));
      expect(deserialized.title, equals('Master Service Agreement'));
      expect(deserialized.recipients.length, equals(2));
      expect(deserialized.recipients[0].name, equals('Alice Johnson'));
      expect(deserialized.fields.length, equals(1));
      expect(deserialized.fields[0].fieldType, equals(SignatureFieldType.signature));
      expect(deserialized.auditLogs.length, equals(1));
    });

    test('SignatureRequestService workflow simulation', () async {
      final pdfBytes = createTestPdfWithContent();

      final recipients = [
        SignatureRecipientItem(id: 'r1', name: 'Carol Danvers', email: 'carol@example.com', orderIndex: 0),
        SignatureRecipientItem(id: 'r2', name: 'David Banner', email: 'david@example.com', orderIndex: 1),
      ];

      final fields = [
        SignatureFieldItem(
          id: 'f1',
          recipientId: 'r1',
          recipientEmail: 'carol@example.com',
          fieldType: SignatureFieldType.signature,
          pageIndex: 0,
          normalizedX: 0.1,
          normalizedY: 0.7,
          normalizedWidth: 0.3,
          normalizedHeight: 0.1,
        ),
      ];

      addTearDown(SignatureRequestService.resetTestOverrides);
      final store = <SignatureRequestItem>[];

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
        final item = SignatureRequestItem(
          id: 'req_test_1',
          title: title,
          message: message,
          originalFileName: fileName,
          signingOrder: signingOrder,
          status: RequestStatus.sent,
          createdAt: DateTime.now(),
          recipients: recipients
              .asMap()
              .entries
              .map((e) => SignatureRecipientItem(
                    id: 'rec_${e.key}',
                    name: e.value.name,
                    email: e.value.email,
                    orderIndex: e.key,
                    tokenHash: 'tok_test_${e.key}',
                    status: RecipientStatus.sent,
                  ))
              .toList(),
          fields: fields,
        );
        store.add(item);
        return item;
      };

      SignatureRequestService.getSigningContextOverride = (tokenHash) async {
        final req = store.first;
        final rec = req.recipients.firstWhere((r) => r.tokenHash == tokenHash);
        return RecipientSigningContext(
          requestId: req.id,
          title: req.title,
          message: req.message,
          status: req.status,
          signingOrder: req.signingOrder,
          expiresAt: req.expiresAt,
          recipient: rec,
          fields: req.fields,
          allRecipients: req.recipients,
        );
      };

      SignatureRequestService.submitSignatureOverride = ({
        required tokenHash,
        required fieldValues,
        signatureData,
      }) async =>
          true;

      SignatureRequestService.listRequestsOverride = ({statusFilter}) async => List.unmodifiable(store);
      SignatureRequestService.sendReminderOverride = (id) async => true;
      SignatureRequestService.cancelRequestOverride = (id) async => true;

      // 1. Create request
      final created = await SignatureRequestService.createRequest(
        fileBytes: pdfBytes,
        fileName: 'contract.pdf',
        title: 'Project Contract',
        signingOrder: SigningOrder.parallel,
        recipients: recipients,
        fields: fields,
      );

      expect(created.id, isNotEmpty);
      expect(created.recipients.length, equals(2));
      expect(created.recipients[0].tokenHash, isNotNull);

      // 2. Query signing context via recipient token
      final token = created.recipients[0].tokenHash!;
      final context = await SignatureRequestService.getSigningContext(token);
      expect(context.title, equals('Project Contract'));
      expect(context.recipient.email, equals('carol@example.com'));

      // 3. Recipient signs
      final submitSuccess = await SignatureRequestService.submitSignature(
        tokenHash: token,
        fieldValues: [
          {'fieldId': 'f1', 'value': 'signed_data_test'}
        ],
      );
      expect(submitSuccess, isTrue);

      // 4. List requests
      final list = await SignatureRequestService.listRequests();
      expect(list.any((r) => r.id == created.id), isTrue);

      // 5. Send reminder
      final reminderSuccess = await SignatureRequestService.sendReminder(created.id);
      expect(reminderSuccess, isTrue);

      // 6. Cancel request
      final cancelSuccess = await SignatureRequestService.cancelRequest(created.id);
      expect(cancelSuccess, isTrue);
    });
  });

  group('Tool 72: AI Question Generator Grounding & Export Tests', () {
    test('Question models and serialization', () {
      final q = GeneratedQuestion(
        id: 'q1',
        question: 'What is the primary function of the Vertex Vault Engine?',
        type: QuestionType.multipleChoice,
        difficulty: QuestionDifficulty.medium,
        options: [
          'Cryptographically authenticated storage gateway',
          'Temporary in-memory cache',
          'Client-side preview renderer',
        ],
        correctAnswer: 'Cryptographically authenticated storage gateway',
        explanation: 'Confirmed by document architecture section on page 1.',
        pageReference: 1,
        groundedSnippet: 'The Vertex Vault Engine is defined as a cryptographically authenticated decentralized storage gateway.',
      );

      final jsonMap = q.toJson();
      final parsed = GeneratedQuestion.fromJson(jsonMap);

      expect(parsed.id, equals('q1'));
      expect(parsed.type, equals(QuestionType.multipleChoice));
      expect(parsed.options.length, equals(3));
      expect(parsed.pageReference, equals(1));
      expect(parsed.groundedSnippet, contains('cryptographically authenticated'));
    });

    test('AiQuestionService.generateQuestions extracts PDF pages and parses grounded questions', () async {
      SharedPreferences.setMockInitialValues({});
      FlutterSecureStorage.setMockInitialValues({
        AppConstants.keyAccessToken: 'test-access-token',
      });

      late Map<String, dynamic> capturedBody;
      ApiClient.setHttpClientForTesting(
        MockClient((request) async {
          capturedBody = jsonDecode(request.body) as Map<String, dynamic>;
          final pages = capturedBody['pages'] as List<dynamic>? ?? [];
          expect(pages.length, equals(2));
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'documentTitle': 'architecture.pdf',
                'totalPages': pages.length,
                'durationMs': 120,
                'jobId': 'job_test_local',
                'generatedAt': DateTime.now().toIso8601String(),
                'questions': [
                  {
                    'id': 'q1',
                    'question': 'What encryption standard does the Vertex Vault Engine enforce?',
                    'type': 'multiple_choice',
                    'difficulty': 'medium',
                    'options': ['AES-256 GCM', 'DES-56', 'RC4', 'ROT13'],
                    'correctAnswer': 'AES-256 GCM',
                    'explanation': 'Grounded in page 1.',
                    'pageReference': 1,
                    'groundedSnippet': 'It enforces AES-256 GCM encryption on all incoming file payloads.',
                  },
                  {
                    'id': 'q2',
                    'question': 'True or False: A quorum requires at least 66% of active cluster nodes.',
                    'type': 'true_false',
                    'difficulty': 'medium',
                    'options': ['True', 'False'],
                    'correctAnswer': 'True',
                    'explanation': 'Grounded in page 2.',
                    'pageReference': 2,
                    'groundedSnippet': 'A quorum requires a minimum threshold of sixty-six percent of active cluster nodes.',
                  },
                  {
                    'id': 'q3',
                    'question': 'How long do user access tokens remain valid during inactivity?',
                    'type': 'short_answer',
                    'difficulty': 'medium',
                    'options': [],
                    'correctAnswer': 'Fifteen minutes',
                    'explanation': 'Grounded in page 1.',
                    'pageReference': 1,
                    'groundedSnippet': 'All user access tokens expire strictly after fifteen minutes of total inactivity.',
                  },
                  {
                    'id': 'q4',
                    'question': 'What is the heartbeat timer interval across all nodes?',
                    'type': 'short_answer',
                    'difficulty': 'medium',
                    'options': [],
                    'correctAnswer': 'Two hundred milliseconds',
                    'explanation': 'Grounded in page 2.',
                    'pageReference': 2,
                    'groundedSnippet': 'The heartbeat timer interval is calibrated to two hundred milliseconds across all nodes.',
                  },
                  {
                    'id': 'q5',
                    'question': 'Within how many seconds do network partitions trigger automatic failover?',
                    'type': 'short_answer',
                    'difficulty': 'medium',
                    'options': [],
                    'correctAnswer': 'Three seconds',
                    'explanation': 'Grounded in page 2.',
                    'pageReference': 2,
                    'groundedSnippet': 'Network partitions trigger automatic failover procedures within three seconds.',
                  },
                ],
              },
            }),
            200,
          );
        }),
      );

      try {
        final pdfBytes = createTestPdfWithContent();

        final result = await AiQuestionService.generateQuestions(
          fileBytes: pdfBytes,
          fileName: 'architecture.pdf',
          questionTypes: [
            QuestionType.multipleChoice,
            QuestionType.trueFalse,
            QuestionType.shortAnswer,
          ],
          difficulty: QuestionDifficulty.medium,
          count: 5,
        );

        expect(capturedBody['fileName'], equals('architecture.pdf'));
        expect(result.documentTitle, equals('architecture.pdf'));
        expect(result.totalPages, equals(2));
        expect(result.questions.length, equals(5));

        for (final q in result.questions) {
          expect(q.question, isNotEmpty);
          expect(q.correctAnswer, isNotEmpty);
          expect(q.explanation, isNotEmpty);
          expect(q.groundedSnippet, isNotEmpty);
          expect(q.pageReference, isIn([1, 2]));
        }

        final mcq = result.questions.firstWhere((q) => q.type == QuestionType.multipleChoice);
        expect(mcq.options.length, greaterThanOrEqualTo(2));
        expect(mcq.options, contains(mcq.correctAnswer));

        final tf = result.questions.firstWhere((q) => q.type == QuestionType.trueFalse);
        expect(tf.options, equals(['True', 'False']));
      } finally {
        ApiClient.resetHttpClientForTesting();
      }
    });

    test('Export question set to PDF produces valid document bytes', () {
      final result = QuestionSetResult(
        documentTitle: 'System_Spec.pdf',
        totalPages: 2,
        questions: [
          GeneratedQuestion(
            id: 'q1',
            question: 'What encryption standard is enforced by the Vertex Vault Engine?',
            type: QuestionType.multipleChoice,
            difficulty: QuestionDifficulty.hard,
            options: ['AES-256 GCM', 'DES-56', 'RSA-1024', 'Plaintext'],
            correctAnswer: 'AES-256 GCM',
            explanation: 'Grounded in Page 1 security specifications.',
            pageReference: 1,
            groundedSnippet: 'It enforces AES-256 GCM encryption on all incoming file payloads.',
          ),
          GeneratedQuestion(
            id: 'q2',
            question: 'True or False: A quorum requires a minimum threshold of sixty-six percent of active nodes.',
            type: QuestionType.trueFalse,
            difficulty: QuestionDifficulty.easy,
            options: ['True', 'False'],
            correctAnswer: 'True',
            explanation: 'Grounded in Page 2 consensus parameters.',
            pageReference: 2,
            groundedSnippet: 'A quorum requires a minimum threshold of sixty-six percent of active cluster nodes.',
          ),
        ],
        durationMs: 450,
        jobId: 'job_test_123',
        generatedAt: DateTime.now(),
      );

      final pdfBytes = AiQuestionService.exportToPdf(result);
      expect(pdfBytes, isNotEmpty);

      // Verify valid PDF header "%PDF-"
      final header = String.fromCharCodes(pdfBytes.sublist(0, 5));
      expect(header, equals('%PDF-'));

      // Verify document opens in Syncfusion PDF parser
      final doc = sf.PdfDocument(inputBytes: pdfBytes);
      expect(doc.pages.count, greaterThanOrEqualTo(1));
      doc.dispose();
    });

    test('Export question set to structured plain text format', () {
      final result = QuestionSetResult(
        documentTitle: 'System_Spec.pdf',
        totalPages: 2,
        questions: [
          GeneratedQuestion(
            id: 'q1',
            question: 'What is the heartbeat interval?',
            type: QuestionType.shortAnswer,
            difficulty: QuestionDifficulty.easy,
            options: const [],
            correctAnswer: 'Two hundred milliseconds',
            explanation: 'Explicitly calibrated on page 2.',
            pageReference: 2,
            groundedSnippet: 'The heartbeat timer interval is calibrated to two hundred milliseconds across all nodes.',
          ),
        ],
        durationMs: 200,
        jobId: 'job_test_456',
        generatedAt: DateTime.now(),
      );

      final txt = AiQuestionService.exportToTxt(result);
      expect(txt, contains('VERTEX DOCS — AI QUESTION SET'));
      expect(txt, contains('Document: System_Spec.pdf'));
      expect(txt, contains('What is the heartbeat interval?'));
      expect(txt, contains('Correct Answer: Two hundred milliseconds'));
      expect(txt, contains('Page 2'));
    });
  });
}
